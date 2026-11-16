"use client";

import { FeedTrackRow } from "@/components/feed/feed-track-row";
import { ArtistRow } from "@/components/search/artist-row";
import { TrackRowsSkeleton } from "@/components/skeletons";
import type { SearchArtist, SearchSong } from "@/lib/search/constants";

export type SearchPhase = "idle" | "loading" | "done" | "error";

export type SearchShown = {
  /** The term these results answer: what is printed in "Nothing matches". */
  term: string;
  songs: SearchSong[];
  artists: SearchArtist[];
};

/**
 * What is under the search box, for each state it can be in:
 *
 *   idle      nothing searched yet (empty box, or fewer than two characters)
 *   loading   a search is in flight. The last results stay on screen until the
 *             new ones arrive, so typing does not make the list flash; the
 *             skeleton shows only when there is nothing to keep.
 *   done      Songs, then Artists, or the "nothing matches" line
 *   error     one line and a way to try again
 *
 * Purely presentational: the searching and the timing live in SearchScreen.
 * The term is rendered as a JSX text child, so it is escaped like any text.
 */
export function SearchResults({
  phase,
  shown,
  onRetry,
}: {
  phase: SearchPhase;
  shown: SearchShown | null;
  onRetry: () => void;
}) {
  const hasResults =
    shown !== null && (shown.songs.length > 0 || shown.artists.length > 0);

  // One sentence for a screen reader, whatever the screen is doing. Without it
  // results appearing under a text box are silent.
  let announcement = "";
  if (phase === "loading") announcement = "Searching";
  else if (phase === "error") announcement = "Search failed";
  else if (phase === "done" && shown) {
    announcement = hasResults
      ? `${shown.songs.length} ${shown.songs.length === 1 ? "song" : "songs"}, ${shown.artists.length} ${shown.artists.length === 1 ? "artist" : "artists"}`
      : "No results";
  }

  return (
    <div aria-busy={phase === "loading"}>
      <p role="status" className="sr-only">
        {announcement}
      </p>

      {phase === "error" ? (
        <div className="px-5 py-8 text-center">
          <p role="alert" className="text-sm text-danger">
            Couldn&rsquo;t search right now.
          </p>
          <button
            type="button"
            onClick={onRetry}
            className="mt-2 inline-flex min-h-11 items-center px-3 text-sm font-bold text-accent-text"
          >
            Try again
          </button>
        </div>
      ) : shown === null ? (
        phase === "loading" ? (
          <TrackRowsSkeleton count={5} className="px-3 pt-2" />
        ) : (
          <p className="px-5 py-12 text-center text-sm text-muted">
            Search songs and artists on Ohun
          </p>
        )
      ) : !hasResults ? (
        phase === "loading" ? (
          <TrackRowsSkeleton count={5} className="px-3 pt-2" />
        ) : (
          <p className="break-words px-5 py-12 text-center text-sm text-muted">
            Nothing on Ohun matches &ldquo;{shown.term}&rdquo; yet
          </p>
        )
      ) : (
        <>
          {shown.songs.length > 0 ? (
            <section aria-labelledby="search-songs">
              <h2
                id="search-songs"
                className="px-5 pb-1 pt-4 text-lg font-extrabold"
              >
                Songs
              </h2>
              <ul className="px-3">
                {shown.songs.map((song) => (
                  <li key={song.id}>
                    <FeedTrackRow track={song} />
                  </li>
                ))}
              </ul>
            </section>
          ) : null}

          {shown.artists.length > 0 ? (
            <section aria-labelledby="search-artists">
              <h2
                id="search-artists"
                className="px-5 pb-1 pt-5 text-lg font-extrabold"
              >
                Artists
              </h2>
              <ul className="px-3">
                {shown.artists.map((artist) => (
                  <li key={artist.id}>
                    <ArtistRow artist={artist} />
                  </li>
                ))}
              </ul>
            </section>
          ) : null}
        </>
      )}
    </div>
  );
}
