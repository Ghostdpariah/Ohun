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
 * Separate buckets from the ones /signup uses (`ip` and `email` at 10/h), so a
 * visitor working through a join link cannot exhaust the invite-code path's
 * allowance or vice versa. check_rate_limit() takes the bucket as free text,
 * so these needed no migration.
 *
 * join_miss is the per-IP ceiling on referral_link_status() MISSES. The status
 * contract distinguishes 'invalid' from 'closed', which means slugs are
 * enumerable by design: a mistyped link has to read differently from a
 * switched-off one. Member slugs are 8 characters out of 1.1e12, but artist and
 * campaign slugs are meant to be readable and are therefore guessable, so the
 * miss rate is capped rather than the disclosure removed.
 */
export const JOIN_LIMITS = {
  ip: { bucket: "join_ip", limit: 100 },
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

/** wa.me carries the message as a query parameter; it must be encoded. */
export function whatsAppShareUrl(slug: string, message: string): string {
  const text = `${message} ${joinUrl(slug)}`;
  return `https://wa.me/?text=${encodeURIComponent(text)}`;
}
