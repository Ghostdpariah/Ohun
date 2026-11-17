import "server-only";

import type { createClient } from "@/lib/supabase/server";
import { MEMBER_BUCKETS, type MemberBucket } from "@/lib/account/constants";

/**
 * Removes every file a member owns, through the Storage API and under their own
 * session, which is the only way they can go: a delete from storage.objects in SQL is
 * refused by Supabase's own trigger, and after the auth user is gone there is no
 * session left to authorise it. The order around this call is in 0036's header:
 *
 *   prepare_account_deletion()  (an artist's track rows go, so the audio and covers
 *                                delete policies, which refuse a file a track still
 *                                points at, let their files go)
 *   removeAllMyFiles()          this
 *   delete_my_account()
 *
 * It lists each bucket's folder for the member's id rather than trusting the database
 * for the paths, so a leftover from a failed publish goes too. It then lists again and
 * reports `left_over` if anything remains: a storage.objects.owner foreign key without
 * a cascade, on projects that have one, would make delete_my_account() fail while any
 * file the member owns is still there, so the caller must not call it on `left_over`.
 *
 * A delete the storage policies refuse is not an error from the API, the object is
 * just not removed, which is why the second listing is the proof and the return value
 * of remove() is not.
 *
 * Never throws; every failure is a returned value. Never logs a path (a path is
 * <member id>/<file id>).
 */

type ServerClient = Awaited<ReturnType<typeof createClient>>;

export type RemoveFilesResult =
  | { ok: true; removed: number }
  | { ok: false; reason: "list" | "remove" | "left_over" };

const PAGE = 100;
/** A member's folder is flat today; this is room for a subfolder, not a loop to trust. */
const MAX_DEPTH = 2;
const MAX_PAGES = 100;

type Listed = { ok: true; paths: string[] } | { ok: false };

async function listFolder(
  supabase: ServerClient,
  bucket: MemberBucket,
  prefix: string,
  depth: number,
): Promise<Listed> {
  const paths: string[] = [];

  for (let page = 0; page < MAX_PAGES; page += 1) {
    const { data, error } = await supabase.storage.from(bucket).list(prefix, {
      limit: PAGE,
      offset: page * PAGE,
      sortBy: { column: "name", order: "asc" },
    });

    if (error) return { ok: false };
    if (!data || data.length === 0) break;

    for (const item of data) {
      // A folder comes back with a null id.
      if (item.id === null) {
        if (depth < MAX_DEPTH) {
          const inner = await listFolder(
            supabase,
            bucket,
            `${prefix}/${item.name}`,
            depth + 1,
          );

          if (!inner.ok) return inner;

          paths.push(...inner.paths);
        }

        continue;
      }

      paths.push(`${prefix}/${item.name}`);
    }

    if (data.length < PAGE) break;
  }

  return { ok: true, paths };
}

export async function removeAllMyFiles(
  supabase: ServerClient,
  userId: string,
): Promise<RemoveFilesResult> {
  let removed = 0;

  try {
    for (const bucket of MEMBER_BUCKETS) {
      const found = await listFolder(supabase, bucket, userId, 0);

      if (!found.ok) return { ok: false, reason: "list" };

      for (let i = 0; i < found.paths.length; i += PAGE) {
        const chunk = found.paths.slice(i, i + PAGE);
        const { error } = await supabase.storage.from(bucket).remove(chunk);

        if (error) return { ok: false, reason: "remove" };

        removed += chunk.length;
      }
    }

    // The proof: nothing is left in any of the three folders.
    for (const bucket of MEMBER_BUCKETS) {
      const left = await listFolder(supabase, bucket, userId, 0);

      if (!left.ok) return { ok: false, reason: "list" };
      if (left.paths.length > 0) return { ok: false, reason: "left_over" };
    }

    return { ok: true, removed };
  } catch {
    return { ok: false, reason: "remove" };
  }
}
