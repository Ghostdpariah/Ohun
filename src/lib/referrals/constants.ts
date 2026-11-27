/**
 * Shared referral constants.
 *
 * No "server-only" and no server imports: the join form, the invite card and
 * the admin forms are all client components and every one of them needs
 * something from here. The only import is env.ts, which reads
 * NEXT_PUBLIC_SITE_URL and is safe in a browser bundle by design.
 *
 * Nothing in this file is a security boundary. The slug pattern below mirrors a
 * CHECK constraint, and the caps mirror app_settings, but the database is what
 * enforces both — these exist so a form can refuse an obviously bad value
 * without a round trip, not so the server can trust what arrives.
 */

import { CAMPUS_SHORT } from "@/lib/brand";
import { siteUrl } from "@/lib/env";

/**
 * Mirrors referral_links_slug_shape in 0016:
 *
 *   check (slug ~ '^[a-z0-9][a-z0-9-]{1,30}$')
 *
 * Lowercase alphanumerics and hyphens, starting with an alphanumeric, 2 to 31
 * characters. If the constraint ever changes, this changes with it.
 */
export const SLUG_PATTERN = /^[a-z0-9][a-z0-9-]{1,30}$/;

export const SLUG_MIN_LENGTH = 2;
export const SLUG_MAX_LENGTH = 31;

/** Mirrors referral_links_label_length in 0016. */
export const LABEL_MAX_LENGTH = 60;

/** Mirrors the 1..5000 range create_campaign_link() and set_link_cap() enforce. */
export const CAP_MIN = 1;
export const CAP_MAX = 5000;

/**
 * Mirrors the `~ '[[:cntrl:]]'` checks in 0009, 0016 and 0018: the C0 range
 * plus DEL. Postgres refuses a label or a terms version containing one, and
 * this lets a form say so in a sentence instead of surfacing invalid_link.
 */
export const CONTROL_CHARS = /[\u0000-\u001f\u007f]/;

/**
 * A link id, as list_links() returns it. Checked before it reaches
 * set_link_active() or set_link_cap() so a junk value produces our own
 * "that link is gone" rather than a 22P02 the copy map has no entry for.
 *
 * Not a security boundary: both functions require is_manager() regardless of
 * what id arrives, and neither leaks anything about an id that does not exist.
 */
export const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Form field names, shared so the client form and the server action cannot
 * drift. A renamed input that only one side knows about fails silently.
 */
export const JOIN_FIELDS = {
  email: "email",
  ageConfirmed: "age_confirmed",
  termsAccepted: "terms_accepted",
  termsVersion: "terms_version",
  slug: "slug",
} as const;

/**
 * Rate-limit buckets and ceilings for the join page.
 *
 * Separate buckets from the ones /signup uses (`ip` at 200/h and `email` at 10/h),
 * so a visitor working through a join link cannot exhaust the invite-code path's
 * allowance or vice versa. The buckets are a closed list in check_rate_limit()
 * and its table CHECK (0020 added these three).
 *
 * join_ip is 500/h, high on purpose. Students share IP addresses: a hostel or a
 * lecture hall is one campus Wi-Fi address, and Nigerian mobile networks put many
 * phones behind one carrier-grade NAT address (CGNAT). A low per-IP ceiling would
 * lock out everybody on that address once a few of them had joined. The per-email
 * limit (join_email, 5/h), join_miss and the Turnstile check on the form are what
 * hold the line against abuse; the IP ceiling only has to stop one machine.
 *
 * join_miss is the per-IP ceiling on referral_link_status() MISSES. The status
 * contract distinguishes 'invalid' from 'closed', which means slugs are
 * enumerable by design: a mistyped link has to read differently from a
 * switched-off one. Member slugs are 8 characters out of 1.1e12, but artist and
 * campaign slugs are meant to be readable and are therefore guessable, so the
 * miss rate is capped rather than the disclosure removed.
 */
export const JOIN_LIMITS = {
  ip: { bucket: "join_ip", limit: 500 },
  email: { bucket: "join_email", limit: 5 },
  miss: { bucket: "join_miss", limit: 20 },
} as const;

export const JOIN_WINDOW_SECONDS = 60 * 60;

/** Mirrors the EMAIL_PATTERN in src/app/signup/actions.ts. */
export const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
export const EMAIL_MAX_LENGTH = 254;

/** The four states referral_link_status() reports. */
export type LinkStatus = "open" | "full" | "closed" | "invalid";

/** The three kinds of link. Null when the slug matched nothing. */
export type LinkKind = "member" | "artist" | "campaign";

export type ReferralLinkStatus = {
  status: LinkStatus;
  /**
   * Present only for an OPEN link. A member link always reads "a member" —
   * never the owner's name — so this is safe to render for any kind, but it is
   * NOT safe to interpolate into HTML: artist names are checked for control
   * characters and length only (0009), never for markup. Render it as a JSX
   * text child, which React escapes, and never through
   * dangerouslySetInnerHTML.
   */
  label: string | null;
  kind: LinkKind | null;
  /** The version consent must be recorded against. Returned for every status. */
  terms_version: string;
};

export function isLinkStatus(value: unknown): value is LinkStatus {
  return (
    value === "open" || value === "full" || value === "closed" || value === "invalid"
  );
}

export function isLinkKind(value: unknown): value is LinkKind {
  return value === "member" || value === "artist" || value === "campaign";
}

// ---------------------------------------------------------------------------
// The manager screen
//
// Two row shapes live here rather than in queries.ts, which imports
// "server-only": /admin/links renders both from client components, and a
// client file importing a type out of a server-only module relies on the
// bundler erasing `import type` correctly. Rule 5 in CLAUDE.md is the one that
// has already cost a day, so the shapes sit on the safe side of the line
// instead. Same reason ReferralLinkStatus is here.
// ---------------------------------------------------------------------------

/** A row of list_links() (0018). No owner, no updated_by: both name a person. */
export type AdminLinkRow = {
  id: string;
  slug: string;
  kind: LinkKind;
  /**
   * For a campaign link, what the manager typed. For an artist link, the
   * artist's name — checked for control characters and length only (0009),
   * never for markup, so render it as a JSX text child and never through
   * dangerouslySetInnerHTML. For a member link it is the literal word
   * "Member" (0016), which is why the screen shows the slug instead.
   */
  label: string;
  joins: number;
  active_7d: number;
  max_joins: number;
  active: boolean;
  /** Null until a manager touches the link. Never accompanied by who. */
  updated_at: string | null;
};

/** The app_settings row get_limits(), update_limits() and set_terms_version() return. */
export type AppLimits = {
  signups_open: boolean;
  max_members: number;
  max_joins_per_day: number;
  member_link_max_joins: number;
  artist_link_max_joins: number;
  campaign_default_max_joins: number;
  terms_version: string;
  updated_at: string;
};

/**
 * Form field names for the manager screen. Same reason as JOIN_FIELDS: a
 * renamed input that only one side knows about fails silently, and these are
 * read by five server actions.
 */
export const ADMIN_FIELDS = {
  linkId: "link_id",
  label: "label",
  slug: "slug",
  maxJoins: "max_joins",
  active: "active",
  signupsOpen: "signups_open",
  maxMembers: "max_members",
  maxJoinsPerDay: "max_joins_per_day",
  memberLinkMaxJoins: "member_link_max_joins",
  artistLinkMaxJoins: "artist_link_max_joins",
  campaignDefaultMaxJoins: "campaign_default_max_joins",
  termsVersion: "terms_version",
  currentTermsVersion: "current_terms_version",
} as const;

export type AdminFieldName = (typeof ADMIN_FIELDS)[keyof typeof ADMIN_FIELDS];

/** The pill on a row. */
export const LINK_KIND_LABELS: Record<LinkKind, string> = {
  member: "Member",
  artist: "Artist",
  campaign: "Campaign",
};

/** The filter chips, in the order the design puts them. */
export const LINK_KIND_FILTERS: readonly LinkKind[] = [
  "campaign",
  "artist",
  "member",
];

export const LINK_KIND_PLURALS: Record<LinkKind, string> = {
  member: "Members",
  artist: "Artists",
  campaign: "Campaigns",
};

/**
 * Mirrors the ranges update_limits() enforces (0018). Deliberately separate
 * from CAP_MIN/CAP_MAX above: those mirror set_link_cap(), and the two happen
 * to agree today. Collapsing them would hide it when they stop agreeing.
 */
export const LIMIT_RANGES = {
  maxMembers: { min: 1, max: 5000 },
  maxJoinsPerDay: { min: 1, max: 2000 },
  memberLinkMaxJoins: { min: 1, max: 5000 },
  artistLinkMaxJoins: { min: 1, max: 5000 },
  campaignDefaultMaxJoins: { min: 1, max: 5000 },
} as const;

/** Mirrors the 1..40 range set_terms_version() enforces (0018). */
export const TERMS_VERSION_MAX_LENGTH = 40;

/** Normalises a slug the way referral_link_status() does: lower(btrim(…)). */
export function normaliseSlug(raw: string): string {
  return raw.trim().toLowerCase();
}

/**
 * The absolute URL a member shares. Built from NEXT_PUBLIC_SITE_URL and
 * nothing else — never the request host, which is client-controlled.
 */
export function joinUrl(slug: string): string {
  return `${siteUrl()}/join/${slug}`;
}

/**
 * The same URL without a scheme, for display. "ohun.ng/join/k7p2x9" reads as
 * something you can type; the https:// prefix is noise on a card.
 */
export function joinUrlForDisplay(slug: string): string {
  return joinUrl(slug).replace(/^https?:\/\//, "");
}

/**
 * What a shared link says. The personal one is for a link that is a PERSON's
 * (a member's, an artist's); the neutral one is for a campaign link, which has no
 * person behind it. The URL follows after a space, in the WhatsApp message and in
 * the share sheet alike.
 */
export const SHARE_MESSAGE_PERSONAL = `Join me on Ohun, music-first, for ${CAMPUS_SHORT}:`;
export const SHARE_MESSAGE_NEUTRAL = `Join Ohun, music-first, for ${CAMPUS_SHORT}:`;

/** wa.me carries the message as a query parameter; it must be encoded. */
export function whatsAppShareUrl(slug: string, message: string): string {
  const text = `${message} ${joinUrl(slug)}`;
  return `https://wa.me/?text=${encodeURIComponent(text)}`;
}
