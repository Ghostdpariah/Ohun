import "server-only";

import { cache } from "react";
import { createClient } from "@/lib/supabase/server";

/**
 * Who is signed in, for a page or an action that only needs to know WHO.
 *
 * auth.getUser() asks the Auth server on every call: a network round trip each
 * time, in the proxy, in the page, and again inside every helper the page calls.
 * getClaims() checks the same session token's signature on this machine against
 * the project's published signing keys (fetched once and kept), so it costs no
 * round trip. If the project still signs with a shared secret it quietly falls
 * back to asking the server, exactly as getUser() did, so nothing gets worse.
 *
 * What it does NOT do is notice that a session was revoked on the server before
 * its token expired (an hour). That is acceptable here and is not where the
 * protection lives: the database trusts the same token for every query anyway,
 * suspension is read from the member's own profile row on every request by the
 * proxy, and is_member() is false for a suspended member in every policy.
 *
 * Cached for the length of a request, so a page that calls three helpers which
 * each want the user verifies the token once.
 */

export type CurrentUser = { id: string; email: string | null };

export const getCurrentUser = cache(async (): Promise<CurrentUser | null> => {
  const supabase = await createClient();

  const { data } = await supabase.auth.getClaims();
  const claims = data?.claims;

  if (!claims || typeof claims.sub !== "string") return null;

  return {
    id: claims.sub,
    email: typeof claims.email === "string" ? claims.email : null,
  };
});
