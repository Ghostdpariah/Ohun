import type { ReferralLinkStatus } from "@/lib/referrals/constants";

/**
 * What a /join/[slug] link preview shows, decided from the public answer of
 * referral_link_status() and nothing else.
 *
 * The function already withholds what must not be shown: a closed or full link
 * has no label at all, a member link's label is the words "a member" and never a
 * name, and an invalid slug has none either. This only chooses a picture:
 *
 *   label    an open campaign or artist link: its label is the headline
 *   invited  an open member link, or an open link with nothing usable to show:
 *            a generic "you're invited", with no name of any kind
 *   default  everything else (closed, full, invalid, an error): the same image as
 *            the site's own, so a preview never says which of those it was
 *
 * Pure, so it can be run without a database.
 */
export type JoinPreview =
  | { kind: "default" }
  | { kind: "invited" }
  | { kind: "label"; label: string };

const MAX_LABEL = 80;

/** Control characters out, whitespace collapsed, cut to a length one image holds. */
function cleanLabel(raw: string): string {
  return (
    raw
      // eslint-disable-next-line no-control-regex -- control characters are the point
      .replace(/[\u0000-\u001f\u007f]+/g, " ")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, MAX_LABEL)
      .trim()
  );
}

export function joinPreview(status: ReferralLinkStatus | null): JoinPreview {
  if (!status || status.status !== "open") return { kind: "default" };

  if (status.kind === "member") return { kind: "invited" };

  const label = status.label === null ? "" : cleanLabel(status.label);

  if (label === "" || label.toLowerCase() === "a member") {
    return { kind: "invited" };
  }

  return { kind: "label", label };
}
