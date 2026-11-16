import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { getTrackForPlayback } from "@/lib/tracks/queries";
import { SIGNED_URL_SECONDS } from "@/lib/tracks/constants";
import { logServerError } from "@/lib/log";

/**
 * Playback route handler.
 *
 * Flow:
 *   1. Authenticate the user via their session cookie.
 *   2. Read the track through RLS (getTrackForPlayback selects audio_path
 *      server-side — it never reaches a client component).
 *   3. createSignedUrl(audio_path, SIGNED_URL_SECONDS) on the user's own
 *      session.
 *   4. Redirect to the signed URL so the <audio> element can stream it.
 *
 * The signed URL is never logged, never returned in a JSON body, and never
 * passed through a client component. The only place it appears is the
 * redirect Location header, which the browser follows directly.
 *
 * If the track is missing, removed, or the signed URL cannot be created, the
 * handler returns a 404 with a plain message. The feed and player handle
 * this gracefully and keep working.
 */

const UNAVAILABLE_MESSAGE = "This track's audio is unavailable right now.";

/**
 * A uuid, in the form Postgres renders one.
 *
 * Anything else cannot match a row, and passing it to a uuid column would
 * raise a cast error (22P02) that surfaces as a 500 — a server fault where the
 * honest answer is "no such track". Checking the shape first keeps a junk URL
 * from ever reaching the database.
 */
const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function GET(
  _request: NextRequest,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;

  if (!UUID_PATTERN.test(id)) {
    return NextResponse.json(
      { error: UNAVAILABLE_MESSAGE },
      { status: 404 },
    );
  }

  // --- 1. Authenticate ---
  const supabase = await createClient();

  const user = await getCurrentUser();

  if (!user) {
    return NextResponse.json({ error: UNAVAILABLE_MESSAGE }, { status: 401 });
  }

  // --- 2. Read the track through RLS ---
  const result = await getTrackForPlayback(id);

  if (result.status === "error") {
    logServerError("playback:route", result.error);
    return NextResponse.json(
      { error: UNAVAILABLE_MESSAGE },
      { status: 500 },
    );
  }

  if (result.status === "not-found") {
    return NextResponse.json(
      { error: UNAVAILABLE_MESSAGE },
      { status: 404 },
    );
  }

  // --- 3. Create the signed URL on the user's own session ---
  const { data: signedUrlData, error: signedUrlError } =
    await supabase.storage
      .from("audio")
      .createSignedUrl(result.track.audio_path, SIGNED_URL_SECONDS);

  if (signedUrlError || !signedUrlData?.signedUrl) {
    // Never log the signed URL — log only the error message.
    logServerError("playback:signedUrl", {
      message: signedUrlError?.message ?? "no signed URL returned",
    });
    return NextResponse.json(
      { error: UNAVAILABLE_MESSAGE },
      { status: 404 },
    );
  }

  // --- 4. Redirect to the signed URL ---
  // The <audio> element follows the redirect and streams from the signed URL.
  // The URL expires after SIGNED_URL_SECONDS (3600).
  return NextResponse.redirect(signedUrlData.signedUrl, {
    headers: {
      // Hint that this is a one-time redirect, not cacheable.
      "Cache-Control": "no-store",
    },
  });
}
