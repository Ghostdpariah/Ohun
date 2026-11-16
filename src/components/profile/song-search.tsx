"use client";

import { useEffect, useRef, useState } from "react";
import { Input } from "@/components/ui/input";
import { reportClientFailure } from "@/lib/monitoring/report";
import {
  SEARCH_BUSY_MESSAGE,
  SEARCH_BUSY_PAUSE_MS,
  SEARCH_DEBOUNCE_MS,
  SEARCH_FALLBACK_TIMEOUT_MS,
  SEARCH_MAX_CHARS,
  SEARCH_MIN_CHARS,
  SEARCH_SERVER_FIRST_MS,
  SEARCH_TIMEOUT_MS,
  SONG_SEARCH_FALLBACK_PATH,
  searchCache,
  type SearchHit,
} from "@/lib/profile/constants";
import {
  buildItunesUrl,
  normaliseSongTerm,
  parseServerHits,
  toSearchHits,
} from "@/lib/profile/itunes";

type SearchStatus = "idle" | "searching" | "error" | "empty" | "busy";

/**
 * Why a search failed, in the four ways the browser's own request can, plus one
 * for a bug and one for the fallback.
 *
 *   timeout     our own 8 s abort fired, before or while the body was read
 *   network     fetch() rejected, so there was no response to look at: the
 *               browser refused or could not make the request (offline, DNS,
 *               TLS, a blocker, or CORS hiding a response)
 *   http        a response came back with a status that is not a success
 *   parse       a 2xx came back but the body was not JSON
 *   unexpected  anything else: a bug in this file, not the network
 *   server      the app's OWN route failed when it was asked first (see below)
 *
 * Only the class and the status are ever reported, never the search term, an
 * error message or any of the response (src/lib/monitoring/report.ts).
 */
type FailureClass =
  | "timeout"
  | "network"
  | "http"
  | "parse"
  | "unexpected"
  | "server";

/** How the server fallback went, for the failure it was tried after. */
type FallbackOutcome = "ok" | "busy" | "failed" | "aborted";

type Failure = {
  failureClass: FailureClass;
  httpStatus?: number;
  fallback?: FallbackOutcome;
  /** What our own route answered, when the fallback was asked and did not succeed. */
  server?: { status?: number; reason?: string };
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
      // Whether the server fallback rescued it: the number that says if the
      // fallback is worth having.
      ...(failure.fallback === undefined ? {} : { fallback: failure.fallback }),
      // Where the fallback went wrong: the route's own HTTP status and its
      // fixed-word reason (member, upstream_http_403, upstream_unreachable...).
      ...(failure.server?.status === undefined
        ? {}
        : { server_status: String(failure.server.status) }),
      ...(failure.server?.reason === undefined
        ? {}
        : { server_reason: failure.server.reason }),
    },
    extra: { elapsed_ms: failure.elapsedMs, online: failure.online },
    fingerprint: [
      "pinned-song-search",
      failure.failureClass,
      failure.httpStatus === undefined ? "" : String(failure.httpStatus),
      failure.fallback ?? "",
      failure.server?.reason ?? "",
    ],
  });
}

/**
 * One attempt with its own time limit that also stops when the screen does.
 *
 * `parent` is aborted when the text changes or the box goes away; the attempt's
 * own signal is aborted by that OR by its timeout, and `timedOut()` says which,
 * so a timeout is a failure to report and a parent abort is somebody else's
 * business. done() must be called when the attempt ends.
 */
function attempt(parent: AbortSignal, ms: number) {
  const controller = new AbortController();
  let timedOut = false;

  const onParentAbort = () => controller.abort();
  parent.addEventListener("abort", onParentAbort);

  const timer = setTimeout(() => {
    timedOut = true;
    controller.abort();
  }, ms);

  return {
    signal: controller.signal,
    timedOut: () => timedOut,
    done: () => {
      clearTimeout(timer);
      parent.removeEventListener("abort", onParentAbort);
    },
  };
}

type AppleAnswer =
  | { kind: "ok"; hits: SearchHit[] }
  | { kind: "busy"; status: number };

/**
 * The browser's own request to Apple, so each student carries their own rate
 * limit instead of the whole campus sharing one. Apple sends
 * `access-control-allow-origin: *` on a good answer, so no proxy is needed for
 * the browsers this works in. Throws a SearchFailure; a 403 or 429 is not a
 * failure but "busy".
 */
async function askApple(
  term: string,
  parent: AbortSignal,
): Promise<AppleAnswer> {
  const run = attempt(parent, SEARCH_TIMEOUT_MS);

  try {
    let response: Response;

    try {
      response = await fetch(buildItunesUrl(term), { signal: run.signal });
    } catch {
      // No response at all. If it was our abort it is a timeout; otherwise the
      // browser could not or would not make the request.
      throw new SearchFailure(run.timedOut() ? "timeout" : "network");
    }

    if (response.status === 403 || response.status === 429) {
      return { kind: "busy", status: response.status };
    }

    if (!response.ok) throw new SearchFailure("http", response.status);

    let payload: unknown;

    try {
      payload = await response.json();
    } catch {
      // The abort also cuts a body that is still arriving.
      throw new SearchFailure(run.timedOut() ? "timeout" : "parse");
    }

    return { kind: "ok", hits: toSearchHits(payload) };
  } finally {
    run.done();
  }
}

type ServerAnswer =
  | { kind: "ok"; hits: SearchHit[] }
  | { kind: "busy"; httpStatus?: number; reason?: string }
  | { kind: "failed"; httpStatus?: number; reason?: string };

/** A reason is a short fixed word from our own route; anything else is dropped. */
function cleanReason(value: unknown): string | undefined {
  return typeof value === "string" && /^[a-z0-9_]{1,40}$/.test(value)
    ? value
    : undefined;
}

/**
 * The fallback: the same search, asked of the app's own route, which asks Apple
 * from the server (src/app/api/song-search). Tried only after askApple() failed
 * as an unreachable request does, and first on this tab once it has worked. The
 * term travels in the body of a POST, not the address.
 */
async function askServer(
  term: string,
  parent: AbortSignal,
): Promise<ServerAnswer> {
  const run = attempt(parent, SEARCH_FALLBACK_TIMEOUT_MS);

  try {
    const response = await fetch(SONG_SEARCH_FALLBACK_PATH, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ term }),
      signal: run.signal,
    });

    let body: unknown;

    try {
      body = await response.json();
    } catch {
      // Not our JSON: a login page, a captive portal or a gateway error.
      return { kind: "failed", httpStatus: response.status, reason: "not_json" };
    }

    const status = (body as { status?: unknown } | null)?.status;
    const reason = cleanReason((body as { reason?: unknown } | null)?.reason);

    if (response.ok && status === "ok") {
      const hits = parseServerHits(body);
      if (hits) return { kind: "ok", hits };
      return { kind: "failed", httpStatus: response.status, reason: "bad_shape" };
    }

    if (status === "limited" || status === "busy") {
      return {
        kind: "busy",
        httpStatus: response.status,
        reason: reason ?? (status === "limited" ? "limited" : "busy"),
      };
    }

    return {
      kind: "failed",
      httpStatus: response.status,
      reason: reason ?? (typeof status === "string" ? cleanReason(status) : undefined),
    };
  } catch {
    // fetch() itself rejected: the browser could not reach our own route.
    return { kind: "failed", reason: "fetch_rejected" };
  } finally {
    run.done();
  }
}

/**
 * Set when the fallback has rescued a failed browser request: until then this
 * tab asks the server first. Module scope, so it outlives the search box
 * remounting and dies with the page.
 */
const serverFirst = { until: 0 };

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
    const term = normaliseSongTerm(query);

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

    // Aborted when the text changes or the box unmounts, which stops whatever
    // is in flight, the browser's request or the fallback.
    const lifetime = new AbortController();

    const debounce = setTimeout(async () => {
      const startedAt = Date.now();

      setStatus("searching");
      setFailure(null);

      // Records a failure where the person can see it (development) and where
      // we can (Sentry). One call per failure, and nothing in it comes from
      // the term or the response.
      const note = (
        failureClass: FailureClass,
        httpStatus?: number,
        fallback?: FallbackOutcome,
        server?: Failure["server"],
      ) => {
        const next: Failure = {
          failureClass,
          httpStatus,
          fallback,
          server,
          elapsedMs: Date.now() - startedAt,
          online: typeof navigator === "undefined" ? true : navigator.onLine,
        };
        setFailure(next);
        reportFailure(next);
      };

      const show = (found: SearchHit[]) => {
        searchCache.set(term, found);
        setHits(found);
        setStatus(found.length > 0 ? "idle" : "empty");
      };

      // Apple, or our route, said no: back off for everyone on this tab, not
      // just this keystroke, otherwise every following letter retries and earns
      // another rejection.
      const goBusy = () => {
        const until = Date.now() + SEARCH_BUSY_PAUSE_MS;
        pausedUntilRef.current = until;
        setPausedUntil(until);
        setHits([]);
        setStatus("busy");
      };

      const fail = () => {
        setHits([]);
        setStatus("error");
      };

      // This tab has already found that the browser cannot reach Apple and the
      // fallback can: go straight to it rather than wait out a request that is
      // known to fail.
      if (Date.now() < serverFirst.until) {
        const answer = await askServer(term, lifetime.signal);
        if (lifetime.signal.aborted) return;

        if (answer.kind === "ok") return show(answer.hits);
        if (answer.kind === "busy") return goBusy();

        serverFirst.until = 0;
        note("server", answer.httpStatus, undefined, {
          status: answer.httpStatus,
          reason: answer.reason,
        });
        return fail();
      }

      try {
        const answer = await askApple(term, lifetime.signal);

        if (answer.kind === "ok") return show(answer.hits);

        goBusy();
        note("http", answer.status);
      } catch (error) {
        // Aborted because the text changed or the component unmounted: the
        // next run owns the UI, so leave it alone.
        if (lifetime.signal.aborted) return;

        const failed =
          error instanceof SearchFailure
            ? error
            : new SearchFailure("unexpected");

        // Only a failure that looks like the browser being unable to reach
        // Apple (nothing came back, or it was too slow) is worth a second try
        // from the server. A status or a body that was not JSON means Apple was
        // reached, and the server would meet the same thing.
        if (failed.failureClass !== "network" && failed.failureClass !== "timeout") {
          note(failed.failureClass, failed.httpStatus);
          return fail();
        }

        const answer = await askServer(term, lifetime.signal);

        if (lifetime.signal.aborted) {
          note(failed.failureClass, failed.httpStatus, "aborted");
          return;
        }

        if (answer.kind === "ok") {
          serverFirst.until = Date.now() + SEARCH_SERVER_FIRST_MS;
          note(failed.failureClass, failed.httpStatus, "ok");
          return show(answer.hits);
        }

        if (answer.kind === "busy") {
          note(failed.failureClass, failed.httpStatus, "busy", {
            status: answer.httpStatus,
            reason: answer.reason,
          });
          return goBusy();
        }

        note(failed.failureClass, failed.httpStatus, "failed", {
          status: answer.httpStatus,
          reason: answer.reason,
        });
        fail();
      }
    }, SEARCH_DEBOUNCE_MS);

    // Fires on every keystroke and on unmount: cancels the pending debounce and
    // any request already in flight.
    return () => {
      clearTimeout(debounce);
      lifetime.abort();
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
        maxLength={SEARCH_MAX_CHARS}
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
      {process.env.NODE_ENV === "development" && failure && status !== "searching" ? (
        <p className="mt-0.5 font-mono text-[11px] text-muted">
          dev: {failure.failureClass}
          {failure.httpStatus === undefined ? "" : ` ${failure.httpStatus}`}
          {failure.fallback === undefined ? "" : ` → server ${failure.fallback}`}
          {failure.server?.status === undefined ? "" : ` ${failure.server.status}`}
          {failure.server?.reason === undefined ? "" : ` (${failure.server.reason})`}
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
