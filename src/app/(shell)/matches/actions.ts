"use server";

import type { PlayerTrack } from "@/components/player/queue";
import {
  getAmbientQueue,
  getMatchDetail,
  getMatchPhotoUrls,
  getMyMatchAvatarUrl,
  type DetailResult,
  type PhotoUrlsResult,
} from "@/lib/matches/queries";
import { UUID_PATTERN } from "@/lib/referrals/constants";

/**
 * The reads the matches screen makes AFTER it has loaded.
 *
 * Each exists because it has to sign something. The browser asks the server,
 * with an OFFER id and nothing that names a person, and gets a URL back. That
 * keeps a storage path out of every prop, every piece of state and every
 * action result on the client, and that is ALL it does.
 *
 * It does not hide the candidate. A signed URL carries the storage key it was
 * made from, and profile_photos.path is `<user_id>/<photo_id>.webp` (0022), so
 * the candidate's profile uuid is inside every URL these return and is visible
 * in the browser's network tab. That is the leak docs/SECURITY.md records as
 * accepted for the beta, with the /api/match-photo proxy that would close it in
 * docs/POST_BETA.md. Nothing in this layer prevents it, and it should not be
 * read as if it did.
 *
 * Every one of these is a read, and every one is checked again in the
 * database. match_detail() raises P0047 for an offer that is not the caller's,
 * so an invented or borrowed id gets the same "gone" as a stale one.
 *
 * Writes are NOT here. decide_match(), record_ambient_play() and
 * log_ambient_tap() are called straight from the browser with the member's own
 * session, which is how record_play() already works: a server action would
 * join Next's action queue, and a tap on an artist name must never wait behind
 * one.
 */

/** A uuid is the only shape an offer id can have; junk never reaches Postgres. */
function isOfferId(value: unknown): value is string {
  return typeof value === "string" && UUID_PATTERN.test(value);
}

/** The most photos a card can have, mirroring profile_photos_position_range. */
const MAX_PHOTOS = 6;

export async function getCardDetail(offerId: string): Promise<DetailResult> {
  if (!isOfferId(offerId)) return { status: "gone" };

  return getMatchDetail(offerId);
}

export async function getCardPhotos(
  offerId: string,
  indices: number[],
): Promise<PhotoUrlsResult> {
  if (!isOfferId(offerId)) return { status: "gone" };
  if (!Array.isArray(indices)) return { status: "error" };

  // Bounded and de-duplicated before anything is signed.
  const wanted = [...new Set(indices)]
    .filter((index) => Number.isInteger(index) && index >= 0 && index < MAX_PHOTOS)
    .slice(0, MAX_PHOTOS);

  if (wanted.length === 0) return { status: "ok", urls: {} };

  return getMatchPhotoUrls(offerId, wanted);
}

/**
 * A fresh shuffle for the band when the queue runs out. Null on a failure, so
 * the band can say so instead of falling silent.
 */
export async function fetchAmbientQueue(): Promise<PlayerTrack[] | null> {
  return getAmbientQueue();
}

export async function getMyAvatarUrl(): Promise<string | null> {
  return getMyMatchAvatarUrl();
}
