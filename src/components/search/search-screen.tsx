"use client";

import { useEffect, useRef, useState } from "react";
import { Search, X } from "lucide-react";
import { BackButton } from "@/components/back-button";
import { QueueSource } from "@/components/player/queue-source";
import {
  SearchResults,
  type SearchPhase,
  type SearchShown,
} from "@/components/search/search-results";
import { searchSongsAndArtists } from "@/app/(shell)/search/actions";
import {
  SEARCH_DEBOUNCE_MS,
  SEARCH_MAX_LENGTH,
  normaliseSearchTerm,
} from "@/lib/search/constants";

/**
 * The search screen: a box, and results as you type.
 *
 * Typing waits SEARCH_DEBOUNCE_MS after the last keystroke and asks only for
 * two or more characters. The search is started from the event handler, not an
 * effect, so there is no render-then-fetch step and no state set from an effect.
 *
 * Answers can arrive out of order (a slow earlier search finishing after a
 * quick later one), so each search takes a number and a result is kept only if
 * its number is still the latest. Anything that changes what is wanted, a new
 * keystroke or a cleared box, takes a new number, which discards what is in
 * flight.
 *
 * The songs found are handed to the player as its queue, so Play, Next and
 * Previous walk what is on screen, the same rule as the feed. With no songs the
 * queue is left alone: clearing the box must not stop what is playing from
 * having a queue.
 *
 * Not kept: the text is not in the URL and is gone when the screen is left, so
 * Back from an artist's page returns to an empty box. Putting it in the URL
 * would send everybody's searches to the server logs on every visit.
 */
export function SearchScreen() {
  const [query, setQuery] = useState("");
  const [phase, setPhase] = useState<SearchPhase>("idle");
  const [shown, setShown] = useState<SearchShown | null>(null);

  const inputRef = useRef<HTMLInputElement>(null);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const latestRef = useRef(0);

  // Leaving the screen: stop a pending search and ignore one in flight.
  useEffect(() => {
    return () => {
      if (timerRef.current) clearTimeout(timerRef.current);
      latestRef.current += 1;
    };
  }, []);

  function start(value: string, immediate: boolean) {
    if (timerRef.current) clearTimeout(timerRef.current);

    const id = ++latestRef.current;
    const term = normaliseSearchTerm(value);

    if (term === null) {
      setShown(null);
      setPhase("idle");
      return;
    }

    setPhase("loading");

    timerRef.current = setTimeout(
      async () => {
        const result = await searchSongsAndArtists(term);
        if (id !== latestRef.current) return;

        if (result.status === "ok") {
          setShown({ term, songs: result.songs, artists: result.artists });
          setPhase("done");
        } else {
          setPhase("error");
        }
      },
      immediate ? 0 : SEARCH_DEBOUNCE_MS,
    );
  }

  const songs = shown?.songs ?? [];

  return (
    <div className="pb-4">
      {songs.length > 0 ? (
        <QueueSource tracks={songs} label="Search results" />
      ) : null}

      <header className="sticky top-0 z-10 flex h-[72px] items-center gap-3 bg-bg px-5 pt-3">
        <BackButton label="Back" />

        <form
          role="search"
          className="flex h-12 min-w-0 flex-1 items-center gap-2 rounded-full border-2 border-border bg-surface-1 pl-3 transition-colors focus-within:border-accent-text"
          onSubmit={(event) => {
            event.preventDefault();
            start(query, true);
            // Closes the keyboard so the results are what is on screen.
            inputRef.current?.blur();
          }}
        >
          <Search
            aria-hidden="true"
            size={20}
            strokeWidth={2}
            className="shrink-0 text-muted"
          />
          <input
            ref={inputRef}
            type="search"
            // The point of this screen: the keyboard is already up.
            autoFocus
            value={query}
            onChange={(event) => {
              setQuery(event.target.value);
              start(event.target.value, false);
            }}
            maxLength={SEARCH_MAX_LENGTH}
            enterKeyHint="search"
            autoComplete="off"
            autoCorrect="off"
            autoCapitalize="none"
            spellCheck={false}
            placeholder="Songs and artists"
            aria-label="Search songs and artists"
            className="h-full min-w-0 flex-1 bg-transparent text-base text-text outline-none placeholder:text-muted [&::-webkit-search-cancel-button]:hidden [&::-webkit-search-decoration]:hidden"
          />
          {query.length > 0 ? (
            <button
              type="button"
              aria-label="Clear search"
              onClick={() => {
                setQuery("");
                start("", true);
                inputRef.current?.focus();
              }}
              className="flex size-11 shrink-0 items-center justify-center rounded-full text-muted transition-colors hover:text-text"
            >
              <X aria-hidden="true" size={18} strokeWidth={2} />
            </button>
          ) : null}
        </form>
      </header>

      <SearchResults
        phase={phase}
        shown={shown}
        onRetry={() => start(query, true)}
      />
    </div>
  );
}
