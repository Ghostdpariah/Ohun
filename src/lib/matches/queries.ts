import "server-only";

import type { PlayerTrack } from "@/components/player/queue";
import { logServerError } from "@/lib/log";
import { signedAvatarUrl, signedAvatarUrls } from "@/lib/profile/photo";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { coverPublicUrl } from "@/lib/tracks/storage";
import type {
  MatchCardData,
  MatchDetail,
  SharedArtist,
  SharedSong,
} from "@/lib/matches/types";

/**
 * Everything the matches screens read, and the one place a storage path is
 * turned into a URL.
 *
 * No storage path leaves this module AS DATA. my_matches(), match_detail() and
 * my_connections() all return paths because they must, and every function here
 * either signs them or drops them before anything reaches a client component
 * (docs/SECURITY.md: the same boundary photo-grid.tsx holds for /profile).
 *
 * That is a boundary on props and state, not on what the browser can see. A
 * signed URL embeds the key it was made from, so the candidate's profile uuid
 * is inside every photo URL this module hands out. That leak is accepted for
 * the beta and recorded in docs/SECURITY.md; this module does not prevent it.
 *
 * The functions called, and where each comes from:
 *   my_matches(), match_detail(uuid), my_connections()   0027, 0028
 *   ambient_queue()                                      0028
 *   my_photos()                                          0022
 */

export type DbError = { code: string; message: string };

function toDbError(error: {
  code?: string | null;
  message?: string | null;
}): DbError {
  return {
    code: error.code ?? "unknown",
    message: error.message ?? "no message",
  };
}

// ---------------------------------------------------------------------------
// The stack
// ---------------------------------------------------------------------------

export type MatchesResult =
  | { status: "ok"; cards: MatchCardData[] }
  /** P0046: browsing needs a photo set to Everyone. */
  | { status: "no_photo" }
  | { status: "error"; error: DbError };

type MyMatchesRow = {
  offer_id: string;
  rank: number;
  display_name: string;
  /** Dropped below. The card's photo comes from match_detail(). */
  photo_path: string | null;
  reason: string | null;
  genres: string[] | null;
  intents: string[] | null;
  // 0037. Absent from the row until that migration is applied, hence optional.
  verified?: boolean | null;
  course?: string | null;
  level?: string | null;
  music_skills?: string[] | null;
  prompt_key?: string | null;
  prompt_answer?: string | null;
};

export async function getMatches(): Promise<MatchesResult> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_matches");

  if (error) {
    if (error.code === "P0046" || error.message === "no_photo") {
      return { status: "no_photo" };
    }

    logServerError("matches:my_matches", error);
    return { status: "error", error: toDbError(error) };
  }

  const rows = (data ?? []) as MyMatchesRow[];

  return {
    status: "ok",
    cards: rows.map((row) => ({
      offerId: row.offer_id,
      displayName: row.display_name,
      reason: row.reason,
      intents: row.intents ?? [],
      genres: row.genres ?? [],
      verified: row.verified === true,
      course: row.course ?? null,
      level: row.level ?? null,
      musicSkills: row.music_skills ?? [],
      promptKey: row.prompt_key ?? null,
      promptAnswer: row.prompt_answer ?? null,
    })),
  };
}

// ---------------------------------------------------------------------------
// match_detail()
// ---------------------------------------------------------------------------

type MatchDetailRow = {
  photo_paths: string[] | null;
  shared_artists: unknown;
  shared_songs: unknown;
  shared_genres: string[] | null;
};

type RawDetail =
  | { status: "ok"; row: MatchDetailRow }
  /** P0047 or P0048: not the caller's offer, gone, or already decided. */
  | { status: "gone" }
  | { status: "error" };

async function fetchDetailRow(offerId: string): Promise<RawDetail> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("match_detail", {
    p_offer_id: offerId,
  });

  if (error) {
    if (
      error.code === "P0047" ||
      error.code === "P0048" ||
      error.message === "offer_not_found" ||
      error.message === "already_decided"
    ) {
      return { status: "gone" };
    }

    logServerError("matches:match_detail", error);
    return { status: "error" };
  }

  const row = (Array.isArray(data) ? data[0] : data) as
    | MatchDetailRow
    | undefined;

  return row ? { status: "ok", row } : { status: "error" };
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/**
 * The jsonb arrays arrive typed as `unknown`, and are narrowed field by field
 * rather than cast: an entry that is not the shape the function promises is
 * dropped, not rendered.
 */
function readSharedArtists(
  value: unknown,
): { artistId: string; name: string; photoPath: string | null }[] {
  if (!Array.isArray(value)) return [];

  const out: { artistId: string; name: string; photoPath: string | null }[] = [];

  for (const entry of value) {
    if (!isRecord(entry)) continue;
    if (typeof entry.artist_id !== "string") continue;
    if (typeof entry.name !== "string") continue;

    out.push({
      artistId: entry.artist_id,
      name: entry.name,
      photoPath: typeof entry.photo_path === "string" ? entry.photo_path : null,
    });
  }

  return out;
}

function readSharedSongs(value: unknown): SharedSong[] {
  if (!Array.isArray(value)) return [];

  const out: SharedSong[] = [];

  for (const entry of value) {
    if (!isRecord(entry)) continue;
    if (typeof entry.title !== "string") continue;
    if (typeof entry.artist_name !== "string") continue;

    out.push({
      sourceId: typeof entry.source_id === "string" ? entry.source_id : null,
      title: entry.title,
      artistName: entry.artist_name,
    });
  }

  return out;
}

/**
 * Shared artists past this many are not shown, and their avatars are not
 * signed. The expanded card lists what you share, not everything: ruling A2 is
 * about not paying for what nobody is about to see.
 */
const MAX_SHARED_ARTISTS = 6;

export type DetailResult =
  | { status: "ok"; detail: MatchDetail }
  | { status: "gone" }
  | { status: "error" };

/**
 * match_detail() for one offer, with photo 0 and the shared artists' avatars
 * signed in a single storage round trip. Every later photo is left null and is
 * signed only when somebody taps to it (getMatchPhotoUrls).
 */
export async function getMatchDetail(offerId: string): Promise<DetailResult> {
  const raw = await fetchDetailRow(offerId);
  if (raw.status !== "ok") return raw;

  const photoPaths = raw.row.photo_paths ?? [];
  const artists = readSharedArtists(raw.row.shared_artists).slice(
    0,
    MAX_SHARED_ARTISTS,
  );

  const toSign: string[] = [];
  if (photoPaths[0]) toSign.push(photoPaths[0]);
  for (const artist of artists) {
    if (artist.photoPath) toSign.push(artist.photoPath);
  }

  const urls = await signedAvatarUrls(toSign);

  const sharedArtists: SharedArtist[] = artists.map((artist) => ({
    artistId: artist.artistId,
    name: artist.name,
    photoUrl: artist.photoPath ? (urls.get(artist.photoPath) ?? null) : null,
  }));

  const photoUrls: (string | null)[] = photoPaths.map((path, index) =>
    index === 0 ? (urls.get(path) ?? null) : null,
  );

  return {
    status: "ok",
    detail: {
      photoCount: photoPaths.length,
      photoUrls,
      sharedArtists,
      sharedSongs: readSharedSongs(raw.row.shared_songs),
      sharedGenres: raw.row.shared_genres ?? [],
    },
  };
}

export type PhotoUrlsResult =
  | { status: "ok"; urls: Record<number, string | null> }
  | { status: "gone" }
  | { status: "error" };

/**
 * URLs for the photos at the given positions of one offer.
 *
 * This asks match_detail() again rather than remembering the paths, because the
 * paths must not exist on the client and the server keeps no state between
 * calls. It is a cheap read, and it is also the check that the offer is still
 * the caller's and still undecided before a URL is handed out.
 */
export async function getMatchPhotoUrls(
  offerId: string,
  indices: number[],
): Promise<PhotoUrlsResult> {
  const raw = await fetchDetailRow(offerId);
  if (raw.status !== "ok") return raw;

  const photoPaths = raw.row.photo_paths ?? [];

  const wanted = indices
    .filter((index) => Number.isInteger(index) && index >= 0)
    .filter((index) => index < photoPaths.length);

  const urls = await signedAvatarUrls(wanted.map((index) => photoPaths[index]));

  const out: Record<number, string | null> = {};
  for (const index of wanted) {
    out[index] = urls.get(photoPaths[index]) ?? null;
  }

  return { status: "ok", urls: out };
}

// ---------------------------------------------------------------------------
// The viewer
// ---------------------------------------------------------------------------

/**
 * The viewer's own handles, for the "add one" banner and the handles form.
 * profiles_select_own (0001) limits this to the caller's own row.
 */
export async function getMyHandles(): Promise<
  | { status: "ok"; whatsapp: string | null; instagram: string | null }
  | { status: "error"; error: DbError }
> {
  const supabase = await createClient();

  const user = await getCurrentUser();

  if (!user) {
    return { status: "ok", whatsapp: null, instagram: null };
  }

  const { data, error } = await supabase
    .from("profiles")
    .select("whatsapp,instagram")
    .eq("id", user.id)
    .maybeSingle();

  if (error) {
    logServerError("matches:my_handles", error);
    return { status: "error", error: toDbError(error) };
  }

  const row = data as { whatsapp: string | null; instagram: string | null } | null;

  return {
    status: "ok",
    whatsapp: row?.whatsapp ?? null,
    instagram: row?.instagram ?? null,
  };
}

/**
 * The viewer's own face for the mutual screen: the lowest slot set to
 * Everyone, which is the photo a stranger sees. Only that one is signed, where
 * getMyPhotos() would sign all six.
 */
export async function getMyMatchAvatarUrl(): Promise<string | null> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_photos");

  if (error) {
    logServerError("matches:my_photos", error);
    return null;
  }

  const rows = (data ?? []) as {
    slot: number;
    path: string;
    visibility: string;
  }[];

  const first = rows
    .filter((row) => row.visibility === "everyone")
    .sort((a, b) => a.slot - b.slot)[0];

  return first ? signedAvatarUrl(first.path) : null;
}

// ---------------------------------------------------------------------------
// Connections
// ---------------------------------------------------------------------------

export type ConnectionView = {
  connectionId: string;
  displayName: string;
  photoUrl: string | null;
  whatsapp: string | null;
  instagram: string | null;
  connectedAt: string;
  /** 0037: the OAU badge. False for everybody until that migration is applied. */
  verified: boolean;
};

type MyConnectionsRow = {
  connection_id: string;
  display_name: string;
  photo_path: string | null;
  whatsapp: string | null;
  instagram: string | null;
  connected_at: string;
  verified?: boolean | null;
};

export type ConnectionsResult =
  | { status: "ok"; connections: ConnectionView[] }
  | { status: "error"; error: DbError };

async function fetchConnectionRows(): Promise<
  { status: "ok"; rows: MyConnectionsRow[] } | { status: "error"; error: DbError }
> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_connections");

  if (error) {
    logServerError("matches:my_connections", error);
    return { status: "error", error: toDbError(error) };
  }

  return { status: "ok", rows: (data ?? []) as MyConnectionsRow[] };
}

export async function getConnections(): Promise<ConnectionsResult> {
  const fetched = await fetchConnectionRows();
  if (fetched.status === "error") return fetched;

  const rows = fetched.rows;

  const urls = await signedAvatarUrls(
    rows.flatMap((row) => (row.photo_path ? [row.photo_path] : [])),
  );

  return {
    status: "ok",
    connections: rows.map((row) => ({
      connectionId: row.connection_id,
      displayName: row.display_name,
      photoUrl: row.photo_path ? (urls.get(row.photo_path) ?? null) : null,
      whatsapp: row.whatsapp,
      instagram: row.instagram,
      connectedAt: row.connected_at,
      verified: row.verified === true,
    })),
  };
}

/**
 * The number on the Connections pill: the total, never "unread". There is no
 * column for it. It is the number of rows my_connections() returns.
 */
export async function getConnectionCount(): Promise<number> {
  // Rows only. Signing every connection's photo to count them would put a
  // storage round trip on every visit to /matches for a number.
  const fetched = await fetchConnectionRows();
  return fetched.status === "ok" ? fetched.rows.length : 0;
}

// ---------------------------------------------------------------------------
// Ambient music
// ---------------------------------------------------------------------------

type AmbientQueueRow = {
  queue_position: number;
  track_id: string;
  title: string;
  genre: string;
  artist_id: string;
  artist_name: string;
  cover_path: string | null;
  cover_thumb_path: string | null;
  created_at: string;
};

/**
 * A fresh queue for the band, as the player's own track type. Covers are
 * public URLs, exactly as the feed builds them, so nothing here needs signing;
 * audio is signed per track by /api/play/[id] when it is played.
 *
 * Null means the call failed, which the band treats differently from an empty
 * list: nothing published to play is a normal state, a failure is a fault.
 */
export async function getAmbientQueue(): Promise<PlayerTrack[] | null> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("ambient_queue");

  if (error) {
    logServerError("ambient:ambient_queue", error);
    return null;
  }

  const rows = (data ?? []) as AmbientQueueRow[];

  return rows
    .sort((a, b) => a.queue_position - b.queue_position)
    .map((row) => ({
      id: row.track_id,
      title: row.title,
      artist_name: row.artist_name,
      artist_id: row.artist_id,
      genre: row.genre,
      cover_url: coverPublicUrl(row.cover_thumb_path),
      cover_full_url: coverPublicUrl(row.cover_path),
      created_at: row.created_at,
    }));
}
