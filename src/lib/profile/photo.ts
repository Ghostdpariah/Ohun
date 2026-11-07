import "server-only";

import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";

export const AVATAR_BUCKET = "avatars";
export const AVATAR_MAX_BYTES = 1024 * 1024;
/**
 * An hour is long enough for one page view and short enough that a copied URL
 * dies the same day. The page is server-rendered, so a fresh one is minted on
 * every navigation.
 */
export const AVATAR_SIGNED_URL_SECONDS = 60 * 60;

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
