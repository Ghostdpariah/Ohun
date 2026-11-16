import { SEARCH_MAX_LENGTH } from "@/lib/search/constants";

/**
 * What the search screen remembers for the tab, so Back from an artist's page
 * (or from anywhere a result leads) returns to the same search at the same
 * place instead of an empty box.
 *
 * sessionStorage, deliberately, and not the URL: it belongs to this one tab, it
 * is gone when the tab closes, and it never leaves the device. A search in the
 * address would be in every server log and every shared link.
 *
 * Only the text and the scroll position are kept, never the results. Results
 * are asked for again on the way back, so what comes back is what this member
 * may see now (a block or a takedown since then still applies), and nothing
 * about other people is written to storage.
 *
 * Every call is wrapped: storage can be missing, full or refused (private
 * windows, blocked site data) and the screen has to work without it.
 */
const KEY = "ohun.search.v1";

export type SearchSession = {
  query: string;
  /** Scroll offset of the app's scrolling area, in pixels. */
  scrollTop: number;
};

export function readSearchSession(): SearchSession | null {
  try {
    const raw = window.sessionStorage.getItem(KEY);
    if (!raw) return null;

    const value: unknown = JSON.parse(raw);
    if (typeof value !== "object" || value === null) return null;

    const { query, scrollTop } = value as Record<string, unknown>;

    if (typeof query !== "string" || query.trim() === "") return null;
    if (query.length > SEARCH_MAX_LENGTH) return null;

    return {
      query,
      scrollTop:
        typeof scrollTop === "number" && Number.isFinite(scrollTop)
          ? Math.max(0, Math.round(scrollTop))
          : 0,
    };
  } catch {
    return null;
  }
}

export function writeSearchSession(session: SearchSession): void {
  try {
    window.sessionStorage.setItem(KEY, JSON.stringify(session));
  } catch {
    // Not remembering is fine.
  }
}

export function clearSearchSession(): void {
  try {
    window.sessionStorage.removeItem(KEY);
  } catch {
    // Nothing to clear if it cannot be reached.
  }
}
