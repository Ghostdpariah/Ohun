import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { logServerError } from "@/lib/log";
import { pseudonymise } from "@/lib/rate-limit";
import {
  SEARCH_MIN_CHARS,
  SONG_SEARCH_LIMIT,
  SONG_SEARCH_WINDOW_SECONDS,
  type SongSearchResponse,
} from "@/lib/profile/constants";
import { normaliseSongTerm } from "@/lib/profile/itunes";
import { searchSongsViaServer } from "@/lib/profile/song-search-server";

/**
 * POST /api/song-search: the fallback for the pinned-song search.
 *
 * The browser asks Apple itself and this is only reached after that failed the
 * way an unreachable request fails. It is a door onto Apple, so it is built not
 * to be an open proxy:
 *
 *   * signed-in MEMBERS only (a session, then is_member());
 *   * a per-member allowance (check_rate_limit, bucket song_search, keyed on an
 *     HMAC of the member's id, so the id is never stored);
 *   * the address, the country and every other Apple parameter are fixed in
 *     src/lib/profile/itunes.ts; the caller supplies a term and nothing else;
 *   * the answer is cut down to the title, the artist and Apple's id, as the
 *     browser path does;
 *   * the term goes in the BODY, not the address, so it is not in anyone's
 *     request logs, and it is never logged here either.
 *
 * It must be a POST with a JSON body. A page on another site can make a
 * signed-in member's browser send a form or an image request but not a JSON one
 * without a CORS preflight this route does not answer, so it cannot be driven
 * from elsewhere.
 *
 * What it uses: the function is_member() (0001), the function check_rate_limit()
 * (0003, bucket song_search added in 0033). No table or column is read. Until
 * 0033 is applied the limiter raises 22023 and every call answers "error".
 */

function reply(body: SongSearchResponse, status: number) {
  return NextResponse.json(body, {
    status,
    // Per member and never to be stored by a browser or a shared cache. The
    // shared cache that matters is the server's own, inside searchSongsViaServer.
    headers: { "Cache-Control": "private, no-store" },
  });
}

export async function POST(request: NextRequest) {
  try {
    const user = await getCurrentUser();
    if (!user) return reply({ status: "unauthorized" }, 401);

    if (!request.headers.get("content-type")?.includes("application/json")) {
      return reply({ status: "bad_request" }, 400);
    }

    let raw: unknown;

    try {
      raw = ((await request.json()) as { term?: unknown } | null)?.term;
    } catch {
      return reply({ status: "bad_request" }, 400);
    }

    if (typeof raw !== "string") return reply({ status: "bad_request" }, 400);

    const term = normaliseSongTerm(raw);
    if (term.length < SEARCH_MIN_CHARS) {
      return reply({ status: "bad_request" }, 400);
    }

    const supabase = await createClient();

    const member = await supabase.rpc("is_member");

    if (member.error) {
      logServerError("song-search:member", member.error);
      return reply({ status: "error" }, 503);
    }

    if (member.data !== true) return reply({ status: "forbidden" }, 403);

    // Counted before the cache is looked at, so a member cannot use the cache
    // to hammer the database either.
    const allowance = await supabase.rpc("check_rate_limit", {
      p_bucket: SONG_SEARCH_LIMIT.bucket,
      p_key_hash: pseudonymise(user.id),
      p_limit: SONG_SEARCH_LIMIT.limit,
      p_window_seconds: SONG_SEARCH_WINDOW_SECONDS,
    });

    if (allowance.error) {
      logServerError("song-search:limit", allowance.error);
      return reply({ status: "error" }, 503);
    }

    if (allowance.data !== true) return reply({ status: "limited" }, 429);

    const result = await searchSongsViaServer(term);

    if (result.status === "ok") {
      return reply({ status: "ok", hits: result.hits }, 200);
    }

    if (result.status === "busy") return reply({ status: "busy" }, 503);

    logServerError("song-search:upstream", { message: result.reason });
    return reply({ status: "error" }, 502);
  } catch (error) {
    logServerError("song-search:route", {
      message: error instanceof Error ? error.message : "unknown",
    });
    return reply({ status: "error" }, 500);
  }
}
