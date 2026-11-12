import "server-only";

import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import { AVATAR_BUCKET } from "@/lib/profile/photo-shared";

/**
 * Five minutes, not an hour. A photo is a thumbnail on a page that is rendered
 * on the server and re-rendered on every navigation, so a short window costs
 * nothing in practice and shrinks what a copied URL is worth. Track audio is
 * different: a 3600-second URL there has to outlive a whole listening session
 * (SIGNED_URL_SECONDS in lib/tracks/constants).
 *
 * Server-only, so it stays here rather than in photo-shared.ts: the browser has
 * no reason to know how long a URL it cannot mint will live.
 */
export const AVATAR_SIGNED_URL_SECONDS = 300;

/**
 * Exchanges a storage path for a short-lived URL, using the viewer's own
 * session.
 *
 * The storage SELECT policy decides whether this succeeds — signing is not a
 * way around can_view_avatar(). A refusal, or any other failure, returns null
 * and the caller falls back to the initial letter or the silhouette. That is a
 * deliberate degradation rather than an error page: a missing thumbnail is not
 * a reason to refuse the whole screen.
 *
 * The path itself never reaches a client component. Only the URL does, and the
 * URL expires.
 */
export async function signedAvatarUrl(
  path: string | null,
): Promise<string | null> {
  if (!path) return null;

  const supabase = await createClient();

  const { data, error } = await supabase.storage
    .from(AVATAR_BUCKET)
    .createSignedUrl(path, AVATAR_SIGNED_URL_SECONDS);

  if (error) {
    logServerError("avatars:createSignedUrl", error);
    return null;
  }

  return data?.signedUrl ?? null;
}

/**
 * The same exchange for a whole grid, in one request.
 *
 * Six slots would otherwise be six round trips to storage on every render of
 * /profile. createSignedUrls takes the batch and reports per-path failures,
 * which matters here: one unreadable object must not cost the other five their
 * URLs.
 *
 * Returns a map keyed by path. A path that could not be signed is simply
 * absent, and the caller falls back to the initial for that slot — the same
 * deliberate degradation signedAvatarUrl makes, for the same reason.
 */
export async function signedAvatarUrls(
  paths: string[],
): Promise<Map<string, string>> {
  const urls = new Map<string, string>();

  if (paths.length === 0) return urls;

  const supabase = await createClient();

  const { data, error } = await supabase.storage
    .from(AVATAR_BUCKET)
    .createSignedUrls(paths, AVATAR_SIGNED_URL_SECONDS);

  if (error) {
    logServerError("avatars:createSignedUrls", error);
    return urls;
  }

  for (const entry of data ?? []) {
    // Each entry carries its own error. A refusal on one path is normal — the
    // storage policy is evaluated per object — so it is skipped rather than
    // logged as a fault.
    if (entry.signedUrl && entry.path) {
      urls.set(entry.path, entry.signedUrl);
    }
  }

  return urls;
}
