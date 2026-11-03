/**
 * Builds the public URL for a cover object in the `covers` bucket.
 *
 * The covers bucket is public (the feed shows thumbnails for every track, and
 * signing hundreds of URLs to render a list is the wrong trade). The URL is
 * deterministic from the object path, so it can be built without a Supabase
 * client or a network call.
 *
 * Used by server components to pass a full URL to <img src=...> — the path
 * itself comes from the tracks table (cover_path / cover_thumb_path), which
 * is in the schema contract and readable through RLS.
 */

import { supabaseEnv } from "@/lib/env";

/**
 * Returns the public URL for a cover object, or null if the path is null.
 *
 * The URL is `${SUPABASE_URL}/storage/v1/object/public/covers/${path}`.
 * NEXT_PUBLIC_SUPABASE_URL is public by design, so this is safe to render
 * in a server component and pass to a client <img>.
 */
export function coverPublicUrl(path: string | null): string | null {
  if (!path) return null;

  const { url } = supabaseEnv();
  return `${url}/storage/v1/object/public/covers/${path}`;
}
