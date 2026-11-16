"use client";

import { useEffect, useRef, useState } from "react";
import { Input } from "@/components/ui/input";
import { reportClientFailure } from "@/lib/monitoring/report";
import {
  SEARCH_BUSY_MESSAGE,
  SEARCH_BUSY_PAUSE_MS,
  SEARCH_DEBOUNCE_MS,
  SEARCH_MIN_CHARS,
  SEARCH_RESULT_LIMIT,
  SEARCH_TIMEOUT_MS,
  searchCache,
  type SearchHit,
} from "@/lib/profile/constants";

type SearchStatus = "idle" | "searching" | "error" | "empty" | "busy";

/**
 * Why a search failed, in the four ways it can, plus one for a bug.
 *
 *   timeout     our own 8 s abort fired, before or while the body was read
 *   network     fetch() rejected, so there was no response to look at: the
 *               browser refused or could not make the request (offline, DNS,
 *               TLS, a blocker, or CORS hiding a response)
 *   http        a response came back with a status that is not a success
 *   parse       a 2xx came back but the body was not JSON
 *   unexpected  anything else: a bug in this file, not the network
 *
 * Only the class and the status are ever reported, never the search term, an
 * error message or any of the response (src/lib/monitoring/report.ts).
 */
type FailureClass = "timeout" | "network" | "http" | "parse" | "unexpected";

type Failure = {
  failureClass: FailureClass;
  httpStatus?: number;
  /** How long the request had been running: near zero means refused, not slow. */
  elapsedMs: number;
  online: boolean;
};

class SearchFailure extends Error {
  constructor(
    readonly failureClass: FailureClass,
    readonly httpStatus?: number,
  ) {
    super(failureClass);
  }
}

function reportFailure(failure: Failure): void {
  reportClientFailure({
    message: "Pinned-song search failed",
    tags: {
      failure_class: failure.failureClass,
      ...(failure.httpStatus === undefined
        ? {}
        : { http_status: String(failure.httpStatus) }),
    },
    extra: { elapsed_ms: failure.elapsedMs, online: failure.online },
    fingerprint: [
      "pinned-song-search",
      failure.failureClass,
      failure.httpStatus === undefined ? "" : String(failure.httpStatus),
    ],
  });
}

/**
 * Apple's search service, called straight from the browser, so each student
 * carries their own rate limit instead of the whole campus sharing one. Apple
 * sends `access-control-allow-origin: *`, so no proxy is needed.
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

/** Lowercased and whitespace-collapsed, so "Burna  Boy" hits the same cache key. */
function normalizeTerm(term: string): string {
  return term.trim().replace(/\s+/g, " ").toLowerCase();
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
  const [pausedUntil, setPausedUntil] = useState(0);
  // The last failure, for the development-only line under the error. It is
  // never rendered in production.
  const [failure, setFailure] = useState<Failure | null>(null);

  // The pause deadline is read inside the effect but must not re-trigger it,
  // so it is mirrored in a ref. State drives the render, the ref drives the
  // fetch logic.
  const pausedUntilRef = useRef(0);

  useEffect(() => {
    const term = normalizeTerm(query);

    if (term.length < SEARCH_MIN_CHARS) {
      setHits([]);
      setStatus("idle");
      return;
    }

    // Still inside the cool-off window: say so and make no request at all.
    if (Date.now() < pausedUntilRef.current) {
      setHits([]);
      setStatus("busy");
      return;
    }

    // Cached: show it immediately and skip the debounce entirely, so typing
    // back over a term you already searched is instant.
    const cached = searchCache.get(term);
    if (cached) {
      setHits(cached);
      setStatus(cached.length > 0 ? "idle" : "empty");
      return;
    }

    const controller = new AbortController();
    let timedOut = false;

    const debounce = setTimeout(async () => {
      const startedAt = Date.now();

      const timeout = setTimeout(() => {
        timedOut = true;
        controller.abort();
      }, SEARCH_TIMEOUT_MS);

      // Records a failure where the person can see it (development) and where
      // we can (Sentry). One call per failure, and nothing in it comes from
      // the term or the response.
      const note = (failureClass: FailureClass, httpStatus?: number) => {
        const next: Failure = {
          failureClass,
          httpStatus,
          elapsedMs: Date.now() - startedAt,
          online: typeof navigator === "undefined" ? true : navigator.onLine,
        };
        setFailure(next);
        reportFailure(next);
      };

      setStatus("searching");
      setFailure(null);

      try {
        let response: Response;

        try {
          response = await fetch(buildUrl(term), {
            signal: controller.signal,
          });
        } catch {
          // No response at all. If it was our abort it is a timeout; otherwise
          // the browser could not or would not make the request.
          throw new SearchFailure(timedOut ? "timeout" : "network");
        }

        if (response.status === 403 || response.status === 429) {
          // Apple has said no. Back off for everyone on this tab, not just
          // this keystroke — otherwise every following letter retries and
          // earns another rejection.
          const until = Date.now() + SEARCH_BUSY_PAUSE_MS;
          pausedUntilRef.current = until;
          setPausedUntil(until);
          setHits([]);
          setStatus("busy");
          note("http", response.status);
          return;
        }

        if (!response.ok) throw new SearchFailure("http", response.status);

        let payload: unknown;

        try {
          payload = await response.json();
        } catch {
          // The abort also cuts a body that is still arriving.
          throw new SearchFailure(timedOut ? "timeout" : "parse");
        }

        const next = toHits(payload);

        searchCache.set(term, next);
        setHits(next);
        setStatus(next.length > 0 ? "idle" : "empty");
      } catch (error) {
        // Aborted because the text changed or the component unmounted: the
        // next run owns the UI, so leave it alone.
        if (controller.signal.aborted && !timedOut) return;

        const failed =
          error instanceof SearchFailure
            ? error
            : new SearchFailure("unexpected");

        note(failed.failureClass, failed.httpStatus);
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
  }, [query, pausedUntil]);

  const busy = status === "busy";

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
        disabled={disabled}
        className="h-11 text-[15px]"
      />

      {status === "searching" ? (
        <p className="mt-1.5 text-[13px] text-muted">Searching…</p>
      ) : null}

      {status === "error" ? (
        <p role="status" className="mt-1.5 text-[13px] text-danger">
          Couldn’t search just now. Type it in instead.
        </p>
      ) : null}

      {status === "empty" ? (
        <p className="mt-1.5 text-[13px] text-muted">
          Nothing found. Try a different spelling.
        </p>
      ) : null}

      {busy ? (
        <p role="status" className="mt-1.5 text-[13px] text-danger">
          {SEARCH_BUSY_MESSAGE}
        </p>
      ) : null}

      {/* Development only: why it failed. NODE_ENV is inlined at build time,
          so this is removed from a production bundle. */}
      {process.env.NODE_ENV === "development" &&
      failure &&
      (status === "error" || status === "busy") ? (
        <p className="mt-0.5 font-mono text-[11px] text-muted">
          dev: {failure.failureClass}
          {failure.httpStatus === undefined ? "" : ` ${failure.httpStatus}`}
          {` · ${failure.elapsedMs} ms · ${failure.online ? "online" : "offline"}`}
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
        {busy ? "Type it in instead" : "Can’t find it? Type it in"}
      </button>
    </div>
  );
}
