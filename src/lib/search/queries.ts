import "server-only";

import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { logServerError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
import { coverPublicUrl } from "@/lib/tracks/storage";
import {
  SEARCH_ARTIST_POOL,
  SEARCH_LIMIT,
  likePattern,
  normaliseSearchTerm,
  type SearchArtist,
  type SearchResult,
  type SearchSong,
} from "@/lib/search/constants";

/**
 * Search over published songs and artists.
 *
 * NO new SQL, and nothing here widens what a member can see. Every read goes
 * through the ordinary `tracks` and `artists` selects as the member, so the
 * policies do the hiding exactly as they do for the feed and the artist page:
 * a blocked or suspended artist is not a row (0029, 0030), a track that was
 * taken down is not published, and a non-member reads nothing at all. A search
 * that read through a function or a view of its own would need those rules
 * written a second time, and a second copy is where they go wrong.
 *
 * The reads, in two steps that run side by side:
 *
 *   songs by title    tracks where title matches
 *   artists, then     artists where the name matches, and then the tracks of
 *   their songs       those artists
 *
 * The second is two reads rather than one join with a filter on the joined
 * table: it uses only operators this app already relies on (ilike, in, eq), so
 * there is no embedded-filter syntax to get wrong against a database this
 * file's author cannot run it on.
 *
 * What a term can do: it is matched with ILIKE as plain text. likePattern()
 * escapes the LIKE wildcards, and the value goes to PostgREST as a single
 * filter value (never spliced into an `or=(...)` string, where a comma or a
 * bracket would change the filter). The term is never logged.
 *
 * Cost, for later: a pattern with a leading % cannot use an index, so each
 * search scans `tracks` and `artists`. That is nothing at closed-beta size. At
 * thousands of tracks the replacement is a pg_trgm index, which is a
 * migration and so not done here.
 *
 * Only the 20 newest matching songs of each kind are read before they are
 * ranked, so on a very common term a better match older than those can be
 * missed. At this size a person narrows the term instead, which the screen
 * invites.
 */

type TrackRow = {
  id: string;
  artist_id: string;
  title: string;
  genre: string;
  cover_path: string | null;
  cover_thumb_path: string | null;
  created_at: string;
  artists: { artist_name: string } | null;
};

type ArtistRow = { id: string; artist_name: string };

const TRACK_SELECT = `${selectList("tracks")},artists:artist_id(artist_name)`;

function toSong(row: TrackRow): SearchSong {
  return {
    id: row.id,
    title: row.title,
    artist_name: row.artists?.artist_name ?? "Unknown artist",
    artist_id: row.artist_id,
    genre: row.genre,
    cover_url: coverPublicUrl(row.cover_thumb_path),
    cover_full_url: coverPublicUrl(row.cover_path),
    created_at: row.created_at,
  };
}

export async function searchCatalogue(rawTerm: string): Promise<SearchResult> {
  const term = normaliseSearchTerm(rawTerm);

  // Too short or not text: nothing to look for. Not an error, and not a read.
  if (term === null) return { status: "ok", songs: [], artists: [] };

  const user = await getCurrentUser();
  if (!user) return { status: "error" };

  const supabase = await createClient();
  const pattern = likePattern(term);

  const byTitle = supabase
    .from("tracks")
    .select(TRACK_SELECT)
    .eq("status", "published")
    .ilike("title", pattern)
    .order("created_at", { ascending: false })
    .limit(SEARCH_LIMIT);

  const byArtist = (async () => {
    const artists = await supabase
      .from("artists")
      .select(selectList("artists"))
      .ilike("artist_name", pattern)
      .order("artist_name", { ascending: true })
      .limit(SEARCH_ARTIST_POOL);

    if (artists.error) return { artists, tracks: null };

    const rows = (artists.data ?? []) as unknown as ArtistRow[];
    if (rows.length === 0) return { artists, tracks: null };

    const tracks = await supabase
      .from("tracks")
      .select(TRACK_SELECT)
      .eq("status", "published")
      .in(
        "artist_id",
        rows.map((row) => row.id),
      )
      .order("created_at", { ascending: false })
      .limit(SEARCH_LIMIT);

    return { artists, tracks };
  })();

  const [titleResult, artistResult] = await Promise.all([byTitle, byArtist]);

  if (titleResult.error) {
    logServerError("search:tracks", titleResult.error);
    return { status: "error" };
  }

  if (artistResult.artists.error) {
    logServerError("search:artists", artistResult.artists.error);
    return { status: "error" };
  }

  if (artistResult.tracks?.error) {
    logServerError("search:artist-tracks", artistResult.tracks.error);
    return { status: "error" };
  }

  const lower = term.toLowerCase();

  // A title that starts with the term, then one that contains it, then a song
  // found only through its artist's name. Newest first within each.
  const byId = new Map<string, { song: SearchSong; rank: number }>();

  for (const row of (titleResult.data ?? []) as unknown as TrackRow[]) {
    const rank = row.title.toLowerCase().startsWith(lower) ? 0 : 1;
    byId.set(row.id, { song: toSong(row), rank });
  }

  for (const row of (artistResult.tracks?.data ?? []) as unknown as TrackRow[]) {
    if (byId.has(row.id)) continue;
    byId.set(row.id, { song: toSong(row), rank: 2 });
  }

  const songs = [...byId.values()]
    .sort(
      (a, b) =>
        a.rank - b.rank ||
        b.song.created_at.localeCompare(a.song.created_at),
    )
    .slice(0, SEARCH_LIMIT)
    .map((entry) => entry.song);

  // Artists whose name starts with the term first, then the rest A to Z.
  const artists: SearchArtist[] = (
    (artistResult.artists.data ?? []) as unknown as ArtistRow[]
  )
    .map((row) => ({ id: row.id, artist_name: row.artist_name }))
    .sort((a, b) => {
      const aStarts = a.artist_name.toLowerCase().startsWith(lower) ? 0 : 1;
      const bStarts = b.artist_name.toLowerCase().startsWith(lower) ? 0 : 1;
      return aStarts - bStarts || a.artist_name.localeCompare(b.artist_name);
    })
    .slice(0, SEARCH_LIMIT);

  return { status: "ok", songs, artists };
}
