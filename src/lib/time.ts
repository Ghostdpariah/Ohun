/**
 * How long ago, as a phrase.
 *
 * Formatted on the SERVER by every caller, which is the pattern
 * formatChanged() in /admin/links established: one string, rendered the same
 * way everywhere, with no Intl call in a client component to disagree with the
 * server's output and trip a hydration mismatch.
 *
 * ---- why there is no "today" or "yesterday" -----------------------------
 *
 * Those are claims about a calendar, and this module has no business deciding
 * whose. Somebody who acted at 23:00 and looks at 01:00 acted two hours ago
 * AND yesterday, and only one of those sentences is true in every timezone.
 * Elapsed time is true in all of them, so that is all this says.
 *
 * Returns null rather than a phrase for a value that will not parse or a
 * timestamp from the future — a clock skew should drop the phrase, not count
 * backwards. Callers write the sentence so that it reads without it.
 */
export function timeAgo(value: string | null | undefined): string | null {
  if (!value) return null;

  const parsed = new Date(value);
  if (Number.isNaN(parsed.getTime())) return null;

  const minutes = Math.floor((Date.now() - parsed.getTime()) / 60_000);

  if (minutes < 0) return null;
  if (minutes < 60) return "in the last hour";

  const hours = Math.floor(minutes / 60);
  if (hours < 24) return hours === 1 ? "an hour ago" : `${hours} hours ago`;

  const days = Math.floor(hours / 24);
  if (days < 14) return days === 1 ? "a day ago" : `${days} days ago`;

  const weeks = Math.floor(days / 7);
  return `${weeks} weeks ago`;
}
