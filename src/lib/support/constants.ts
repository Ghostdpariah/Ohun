/**
 * "Report a problem" (Settings): the limits and shapes both sides share. No
 * server imports, so the sheet in the browser and the action on the server read
 * the same numbers.
 *
 * Nothing here is stored. A problem report is one email to
 * APPLICATIONS_NOTIFY_EMAIL (src/app/settings/problem-actions.ts) and there is no
 * table behind it, which is also why there is no list of past reports to show.
 */

/** The longest message. The database has no say in this: it never sees it. */
export const PROBLEM_MAX = 1000;

/** sessionStorage keys for the page trail (src/components/page-trail.tsx). */
export const TRAIL_LAST_KEY = "ohun.trail.last";
export const TRAIL_PREVIOUS_KEY = "ohun.trail.previous";

/**
 * A path as the trail records it: a leading slash and the characters a route can
 * contain. Never a query string and never a fragment, so a link with a token in
 * it cannot ride along in the email by accident.
 */
export const TRAIL_PATH = /^\/[A-Za-z0-9/_\-.\[\]]{0,200}$/;

export type ProblemInput = {
  message: string;
  /** The page they were on before Settings, or null when it is not known. */
  previousPath: string | null;
  /** The page the sheet was opened on. */
  currentPath: string | null;
};

export type ProblemResult = { ok: true } | { ok: false };
