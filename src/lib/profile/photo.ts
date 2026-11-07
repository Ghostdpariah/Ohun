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
