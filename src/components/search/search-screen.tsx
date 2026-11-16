"use client";

import { useCallback, useEffect, useRef, useState } from "react";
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
import {
  clearSearchSession,
  readSearchSession,
  writeSearchSession,
} from "@/lib/search/session";

/**
 * The search screen: a box, and results as you type.
 *
 * Typing waits SEARCH_DEBOUNCE_MS after the last keystroke and asks only for
 * two or more characters. A search is started from the event handler, so there
 * is no render-then-fetch step. The one place state is set from an effect is
 * arriving at the screen, to put back what the tab remembered (below).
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
 * REMEMBERED FOR THE TAB (src/lib/search/session.ts). The text, and how far the
 * results were scrolled, are kept in sessionStorage as they change, so Back from
 * an artist's page lands on the same search in the same place. The text is
 * cleared the moment the box is empty. A fresh open from the feed's magnifier
 * clears it too (SearchLink), so only a RETURN restores. Results are not stored:
 * they are asked for again on arrival, and the scroll position is applied when
 * they have rendered, because there is nothing to scroll to before that. On a
 * return the box is not focused, so the keyboard does not cover what was
 * restored; on a fresh open it is, because the keyboard is the point.
 */
export function SearchScreen() {
  const [query, setQuery] = useState("");
  const [phase, setPhase] = useState<SearchPhase>("idle");
  const [shown, setShown] = useState<SearchShown | null>(null);

  const inputRef = useRef<HTMLInputElement>(null);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const latestRef = useRef(0);

  // The text as last typed, for the scroll listener (which must not re-bind on
  // every keystroke), and a scroll offset waiting for the results to exist.
  const queryRef = useRef("");
  const pendingScrollRef = useRef<number | null>(null);

  const start = useCallback((value: string, immediate: boolean) => {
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
  }, []);

  // Arriving: a remembered search is put back and run at once, a fresh one gets
  // the keyboard. Leaving: stop a pending search and ignore one in flight.
  useEffect(() => {
    const saved = readSearchSession();

    if (saved) {
      queryRef.current = saved.query;
      pendingScrollRef.current = saved.scrollTop > 0 ? saved.scrollTop : null;
      setQuery(saved.query);
      start(saved.query, true);
    } else {
      inputRef.current?.focus();
    }

    return () => {
      if (timerRef.current) clearTimeout(timerRef.current);
      latestRef.current += 1;
    };
  }, [start]);

  // Keep the scroll position of the app's scrolling area (the shell's <main>)
  // while there is a search to come back to. Debounced, so it writes when the
  // scrolling settles and not on every frame of it.
  useEffect(() => {
    const scroller = inputRef.current?.closest("main");
    if (!scroller) return;

    let timer: ReturnType<typeof setTimeout> | null = null;

    const onScroll = () => {
      if (timer) clearTimeout(timer);
      timer = setTimeout(() => {
        if (queryRef.current.trim() === "") return;
        writeSearchSession({
          query: queryRef.current,
          scrollTop: scroller.scrollTop,
        });
      }, 80);
    };

    scroller.addEventListener("scroll", onScroll, { passive: true });

    return () => {
      scroller.removeEventListener("scroll", onScroll);
      if (timer) clearTimeout(timer);
    };
  }, []);

  // The remembered scroll position, applied once, when the first results are on
  // screen. Anything the person does first (typing, clearing) cancels it.
  useEffect(() => {
    if (shown === null || pendingScrollRef.current === null) return;

    const scroller = inputRef.current?.closest("main");
    if (scroller) scroller.scrollTop = pendingScrollRef.current;

    pendingScrollRef.current = null;
  }, [shown]);

  function change(value: string) {
    setQuery(value);
    queryRef.current = value;
    pendingScrollRef.current = null;

    // An empty box is nothing to come back to.
    if (value.trim() === "") clearSearchSession();
    else writeSearchSession({ query: value, scrollTop: 0 });

    start(value, false);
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
            value={query}
            onChange={(event) => change(event.target.value)}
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
                change("");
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
