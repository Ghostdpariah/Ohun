import type { AdminLinkRow } from "@/lib/referrals/constants";

/**
 * The search box on the Artists and Members tabs of /admin/links.
 *
 * It filters the rows list_links() already returned, in the page, so it needs no
 * SQL and reveals nothing the list did not. What it can match is what the list
 * carries: the SLUG of any link, and, for an ARTIST link only, the name (the
 * label is the artist's name). A member link's label is the literal word "Member"
 * (0016) so that no person's name is ever in the row; searching members is by
 * slug only, which is also what the row is identified by.
 *
 * list_links() returns at most 200 links of a kind, most active first, so a link
 * outside those 200 cannot be found here. The page says so when the list is that
 * long.
 *
 * Pure, so it can be run without a database.
 */
export const LINK_SEARCH_MAX = 60;

/** The term as it will be matched: text only, control characters out, one line. */
export function normaliseLinkSearch(raw: unknown): string {
  if (typeof raw !== "string") return "";

  return (
    raw
      // eslint-disable-next-line no-control-regex -- control characters are the point
      .replace(/[\u0000-\u001f\u007f]+/g, " ")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, LINK_SEARCH_MAX)
      .trim()
  );
}

export function filterLinks(
  rows: readonly AdminLinkRow[],
  search: string,
): AdminLinkRow[] {
  const needle = search.toLowerCase();
  if (needle === "") return [...rows];

  return rows.filter(
    (row) =>
      row.slug.toLowerCase().includes(needle) ||
      (row.kind === "artist" && row.label.toLowerCase().includes(needle)),
  );
}
