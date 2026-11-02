"use client";

import { useEffect, useState } from "react";
import { Input } from "@/components/ui/input";
import {
  SEARCH_DEBOUNCE_MS,
  SEARCH_MIN_CHARS,
  SEARCH_RESULT_LIMIT,
  SEARCH_TIMEOUT_MS,
} from "@/lib/profile/constants";

type SearchHit = { id: string; title: string; artist: string };
type SearchStatus = "idle" | "searching" | "error" | "empty";

const BUSY_MESSAGE = "Search is busy right now, type it in instead.";

/**
 * Calls Apple's search service directly from the browser, so each student
 * carries their own rate limit instead of the whole campus sharing one.
 * Apple sends `access-control-allow-origin: *`, so no proxy is needed.
 *
 * Only trackName, artistName and trackId are read. artworkUrl* and previewUrl
 * are deliberately never touched — no Apple artwork or audio is displayed or
 * stored.
 */
function buildUrl(term: string): string {
  const params = new URLSearchParams({
    media: "music",
    entity: "song",
    limit: String(SEARCH_RESULT_LIMIT),
    country: "NG",
    term,
  });

  return `https://itunes.apple.com/search?${params.toString()}`;
}

function toHits(payload: unknown): SearchHit[] {
  const results = (payload as { results?: unknown } | null)?.results;
  if (!Array.isArray(results)) return [];

  const hits: SearchHit[] = [];

  for (const item of results) {
    const row = item as Record<string, unknown>;
    const { trackId, trackName, artistName } = row;

    if (typeof trackId !== "number" && typeof trackId !== "string") continue;
    if (typeof trackName !== "string" || typeof artistName !== "string") continue;
    if (!trackName.trim() || !artistName.trim()) continue;

    hits.push({ id: String(trackId), title: trackName, artist: artistName });
  }

  return hits;
}

export function SongSearch({
  formAction,
  position,
  disabled,
  onTypeManually,
}: {
  formAction: (formData: FormData) => void;
  position?: number;
  disabled: boolean;
  onTypeManually: () => void;
}) {
  const [query, setQuery] = useState("");
  const [hits, setHits] = useState<SearchHit[]>([]);
  const [status, setStatus] = useState<SearchStatus>("idle");

  useEffect(() => {
    const term = query.trim();

    if (term.length < SEARCH_MIN_CHARS) {
      setHits([]);
      setStatus("idle");
      return;
    }

    const controller = new AbortController();
    let timedOut = false;

    const debounce = setTimeout(async () => {
      const timeout = setTimeout(() => {
        timedOut = true;
        controller.abort();
      }, SEARCH_TIMEOUT_MS);

      setStatus("searching");

      try {
        const response = await fetch(buildUrl(term), {
          signal: controller.signal,
        });

        // 403, 429 and anything else non-2xx land in the catch below.
        if (!response.ok) throw new Error(`HTTP ${response.status}`);

        const payload = await response.json();
        const next = toHits(payload);

        setHits(next);
        setStatus(next.length > 0 ? "idle" : "empty");
      } catch {
        // Aborted because the text changed or the component unmounted: the
        // next run owns the UI, so leave it alone.
        if (controller.signal.aborted && !timedOut) return;

        setHits([]);
        setStatus("error");
      } finally {
        clearTimeout(timeout);
      }
    }, SEARCH_DEBOUNCE_MS);

    // Fires on every keystroke and on unmount: cancels the pending debounce and
    // any request already in flight.
    return () => {
      clearTimeout(debounce);
      controller.abort();
    };
  }, [query]);

  return (
    <div>
      <label htmlFor="song-search" className="sr-only">
        Search for a song
      </label>
      <Input
        id="song-search"
        value={query}
        onChange={(event) => setQuery(event.target.value)}
        placeholder="Search for a song"
        autoComplete="off"
        maxLength={80}
        className="h-11 text-[15px]"
      />

      {status === "searching" ? (
        <p className="mt-1.5 text-[13px] text-muted">Searching…</p>
      ) : null}

      {status === "error" ? (
        <p role="status" className="mt-1.5 text-[13px] text-danger">
          {BUSY_MESSAGE}
        </p>
      ) : null}

      {status === "empty" ? (
        <p className="mt-1.5 text-[13px] text-muted">
          Nothing found. Try a different spelling.
        </p>
      ) : null}

      {hits.length > 0 ? (
        <ul className="mt-2 flex flex-col gap-1">
          {hits.map((hit) => (
            <li key={hit.id}>
              <form action={formAction}>
                <input type="hidden" name="title" value={hit.title} />
                <input type="hidden" name="artist" value={hit.artist} />
                <input type="hidden" name="source" value="itunes" />
                <input type="hidden" name="source_id" value={hit.id} />
                {position ? (
                  <input type="hidden" name="position" value={position} />
                ) : null}

                <button
                  type="submit"
                  disabled={disabled}
                  className="w-full rounded-[10px] px-2 py-2 text-left transition-colors hover:bg-surface-2 disabled:opacity-50"
                >
                  <span className="block truncate text-[15px] font-bold">
                    {hit.title}
                  </span>
                  <span className="mt-0.5 block truncate text-[13px] text-muted">
                    {hit.artist}
                  </span>
                </button>
              </form>
            </li>
          ))}
        </ul>
      ) : null}

      <button
        type="button"
        onClick={onTypeManually}
        className="mt-2 w-full rounded-[10px] px-2 py-2 text-left text-[13px] font-bold text-accent-text transition-colors hover:bg-surface-2"
      >
        Can’t find it? Type it in
      </button>
    </div>
  );
}
