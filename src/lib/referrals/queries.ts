import "server-only";

import { cache } from "react";
import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import {
  normaliseSlug,
  type LinkKind,
  type ReferralLinkStatus,
  isLinkStatus,
} from "@/lib/referrals/constants";
import {
  readStatusCache,
  writeStatusCache,
} from "@/lib/referrals/status-cache";

/**
 * Every referral RPC, in one place.
 *
 * Two rules throughout:
 *
 *   * "The call failed" and "the answer is no" are never collapsed. A failed
 *     RPC returns status:"error"; it never degrades to false, null or an empty
 *     list. This is lesson 1 and lesson 7 in docs/SECURITY.md: a schema fault
 *     that renders as "you have no link" is a fault nobody notices.
 *   * No function here reads public.referral_links or public.app_settings
 *     directly. Neither table has any grant for authenticated, by design, so a
 *     select would fail with 42501 — which is exactly what the first run of
 *     test 09 proved, seventeen times.
 */

export type DbError = { code: string; message: string };

export type Result<T> =
  | { status: "ok"; data: T }
  | { status: "error"; error: DbError };

function toDbError(error: {
  code?: string | null;
  message?: string | null;
}): DbError {
  return {
    code: error.code ?? "unknown",
    message: error.message ?? "no message",
  };
}

function fail(scope: string, error: {
  code?: string | null;
  message?: string | null;
}): { status: "error"; error: DbError } {
  logServerError(`referrals:${scope}`, error);
  return { status: "error", error: toDbError(error) };
}

// ---------------------------------------------------------------------------
// The join page
// ---------------------------------------------------------------------------

export type LinkCounts = {
  slug: string;
  joins: number;
  active_7d: number;
  max_joins: number;
  active: boolean;
};

/**
 * referral_link_status(), through the 30-second cache.
 *
 * Callable while signed out — the join page renders before any session exists,
 * and this is the only function in the feature anon may call.
 *
 * `forceFresh` skips the cache for the one place that must not be stale: the
 * server action, which checks the link again before sending an email. A
 * 30-second-old "open" is fine for rendering a page and not fine for acting on.
 */
export async function getLinkStatus(
  rawSlug: string,
  options: { forceFresh?: boolean } = {},
): Promise<Result<ReferralLinkStatus>> {
  const slug = normaliseSlug(rawSlug);

  if (!options.forceFresh) {
    const cached = readStatusCache(slug);
    if (cached) return { status: "ok", data: cached };
  }

  const supabase = await createClient();

  const { data, error } = await supabase.rpc("referral_link_status", {
    p_slug: slug,
  });

  if (error) return fail("referral_link_status", error);

  // The function returns jsonb, so the client hands back `unknown`. Validate
  // the shape rather than casting: a renamed key would otherwise read as
  // undefined and render as a blank page with no error anywhere.
  const row = data as Partial<ReferralLinkStatus> | null;

  if (!row || !isLinkStatus(row.status) || typeof row.terms_version !== "string") {
    return fail("referral_link_status", {
      code: "unexpected",
      message: "referral_link_status returned an unrecognised shape",
    });
  }

  const value: ReferralLinkStatus = {
    status: row.status,
    label: typeof row.label === "string" ? row.label : null,
    kind: (row.kind ?? null) as LinkKind | null,
    terms_version: row.terms_version,
  };

  writeStatusCache(slug, value);

  return { status: "ok", data: value };
}

/**
 * redeem_referral(). Runs in the auth callback, once the person has proved they
 * own the address.
 *
 * Every argument is client-controlled — the join page routes them through auth
 * user_metadata, which anyone holding the public anon key can write — and the
 * function re-validates all of it: the terms version against app_settings, the
 * link's own cap, the campus caps, and whether the caller is already a member.
 * Nothing here is trusted on arrival.
 */
export async function redeemReferral(args: {
  slug: string;
  ageConfirmed: boolean;
  termsAccepted: boolean;
  termsVersion: string;
}): Promise<Result<string>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("redeem_referral", {
    p_slug: normaliseSlug(args.slug),
    p_age_confirmed: args.ageConfirmed,
    p_terms_accepted: args.termsAccepted,
    p_terms_version: args.termsVersion,
  });

  if (error) return fail("redeem_referral", error);

  // Returns the acceptance timestamp, never the profile row.
  return { status: "ok", data: String(data ?? "") };
}

/**
 * accept_terms(). For a member who already existed when 0016 landed, and for
 * anyone re-consenting after set_terms_version().
 *
 * Note the argument order: version first, then the age flag. The SQL signature
 * is accept_terms(p_terms_version, p_age_confirmed), which is the reverse of
 * redeem_referral()'s, and passing them the other way round type-checks fine.
 */
export async function acceptTerms(args: {
  termsVersion: string;
  ageConfirmed: boolean;
}): Promise<Result<string>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("accept_terms", {
    p_terms_version: args.termsVersion,
    p_age_confirmed: args.ageConfirmed,
  });

  if (error) return fail("accept_terms", error);

  return { status: "ok", data: String(data ?? "") };
}

/** current_terms_version(). For /accept-terms; the proxy uses its own cache. */
export async function getCurrentTermsVersion(): Promise<Result<string>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("current_terms_version");

  if (error) return fail("current_terms_version", error);

  if (typeof data !== "string" || data.length === 0) {
    return fail("current_terms_version", {
      code: "unexpected",
      message: "current_terms_version returned no version",
    });
  }

  return { status: "ok", data };
}

// ---------------------------------------------------------------------------
// A member's own links
// ---------------------------------------------------------------------------

/**
 * my_member_link() and my_artist_link() return a table, so the client hands
 * back an array. No rows is a legitimate answer, not an error: a profile
 * created before 0016 and never backfilled has no link, and the invite screen
 * renders an empty state for that rather than a failure.
 */
function firstLinkRow(data: unknown): LinkCounts | null {
  if (!Array.isArray(data) || data.length === 0) return null;
  return data[0] as LinkCounts;
}

export async function getMyMemberLink(): Promise<Result<LinkCounts | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("my_member_link");

  if (error) return fail("my_member_link", error);

  return { status: "ok", data: firstLinkRow(data) };
}

export async function getMyArtistLink(): Promise<Result<LinkCounts | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("my_artist_link");

  if (error) return fail("my_artist_link", error);

  return { status: "ok", data: firstLinkRow(data) };
}

/**
 * artist_share_slug(). Null is the normal answer for a non-member or an artist
 * whose link is switched off — a Share button that cannot work should not
 * render. An ERROR is still an error, so the two stay distinguishable.
 */
export async function getArtistShareSlug(
  artistId: string,
): Promise<Result<string | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("artist_share_slug", {
    p_artist_id: artistId,
  });

  if (error) return fail("artist_share_slug", error);

  return { status: "ok", data: typeof data === "string" ? data : null };
}

// ---------------------------------------------------------------------------
// Roles
// ---------------------------------------------------------------------------

/**
 * is_manager() is true for a manager AND for an admin; is_admin() only for an
 * admin. The app reads both through these functions rather than through
 * profiles.is_manager, because the column is false for an admin — a screen
 * gated on it would lock the admin out of their own page.
 */
export async function getIsManager(): Promise<Result<boolean>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("is_manager");

  if (error) return fail("is_manager", error);

  return { status: "ok", data: data === true };
}

/**
 * Request-scoped memoisation of the two role checks.
 *
 * React's cache() dedupes within a single render pass, so a page that gates a
 * nav row on is_manager() and then renders a section behind the same check
 * makes one RPC rather than two. It is per request — nothing survives to the
 * next one, which is what you want for an authorisation check.
 *
 * Only the cached forms should be used from pages. The uncached ones stay
 * exported for Server Actions, which run outside a render pass and should ask
 * the database fresh every time rather than trust anything memoised.
 */
export const cachedIsManager = cache(getIsManager);

export async function getIsAdmin(): Promise<Result<boolean>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("is_admin");

  if (error) return fail("is_admin", error);

  return { status: "ok", data: data === true };
}

export const cachedIsAdmin = cache(getIsAdmin);

// ---------------------------------------------------------------------------
// The manager surface
// ---------------------------------------------------------------------------

export type AdminLinkRow = {
  id: string;
  slug: string;
  kind: LinkKind;
  label: string;
  joins: number;
  active_7d: number;
  max_joins: number;
  active: boolean;
  /** Null until a manager touches the link. Never accompanied by who. */
  updated_at: string | null;
};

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

/** The narrowed row the three write functions return: no owner, no updated_by. */
export type NarrowLinkRow = {
  id: string;
  slug: string;
  kind: LinkKind;
  label: string;
  max_joins: number;
  active: boolean;
  updated_at: string | null;
};

export async function listLinks(
  kind?: LinkKind,
): Promise<Result<AdminLinkRow[]>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("list_links", {
    p_kind: kind ?? null,
  });

  if (error) return fail("list_links", error);

  return { status: "ok", data: (data ?? []) as AdminLinkRow[] };
}

export async function getLimits(): Promise<Result<AppLimits>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("get_limits");

  if (error) return fail("get_limits", error);

  if (!data || typeof data !== "object") {
    return fail("get_limits", {
      code: "unexpected",
      message: "get_limits returned no row",
    });
  }

  return { status: "ok", data: data as AppLimits };
}

function firstNarrowRow(data: unknown): NarrowLinkRow | null {
  if (!Array.isArray(data) || data.length === 0) return null;
  return data[0] as NarrowLinkRow;
}

/**
 * create_campaign_link(). Omitting maxJoins takes campaign_default_max_joins,
 * which is why the argument is passed as null rather than left out: PostgREST
 * sends exactly the keys given, and null is what the SQL default tests for.
 */
export async function createCampaignLink(args: {
  label: string;
  slug: string;
  maxJoins: number | null;
}): Promise<Result<NarrowLinkRow | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("create_campaign_link", {
    p_label: args.label,
    p_slug: normaliseSlug(args.slug),
    p_max_joins: args.maxJoins,
  });

  if (error) return fail("create_campaign_link", error);

  return { status: "ok", data: firstNarrowRow(data) };
}

export async function setLinkActive(
  linkId: string,
  active: boolean,
): Promise<Result<NarrowLinkRow | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("set_link_active", {
    p_link_id: linkId,
    p_active: active,
  });

  if (error) return fail("set_link_active", error);

  return { status: "ok", data: firstNarrowRow(data) };
}

export async function setLinkCap(
  linkId: string,
  maxJoins: number,
): Promise<Result<NarrowLinkRow | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("set_link_cap", {
    p_link_id: linkId,
    p_max_joins: maxJoins,
  });

  if (error) return fail("set_link_cap", error);

  return { status: "ok", data: firstNarrowRow(data) };
}

/**
 * update_limits(). Admin only, and it also rewrites the max_joins of every
 * member and artist link still sitting on the old default for its kind.
 * Campaign links and hand-set caps are left alone.
 *
 * signupsOpen is nullable: null leaves the switch untouched, so an admin can
 * raise a ceiling without reopening sign-ups by accident.
 */
export async function updateLimits(args: {
  signupsOpen: boolean | null;
  maxMembers: number;
  maxJoinsPerDay: number;
  memberLinkMaxJoins: number;
  artistLinkMaxJoins: number;
  campaignDefaultMaxJoins: number;
}): Promise<Result<AppLimits>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("update_limits", {
    p_signups_open: args.signupsOpen,
    p_max_members: args.maxMembers,
    p_max_joins_per_day: args.maxJoinsPerDay,
    p_member_link_max_joins: args.memberLinkMaxJoins,
    p_artist_link_max_joins: args.artistLinkMaxJoins,
    p_campaign_default_max_joins: args.campaignDefaultMaxJoins,
  });

  if (error) return fail("update_limits", error);

  return { status: "ok", data: data as AppLimits };
}

/**
 * set_terms_version(). Admin only, and separate from update_limits() because
 * it sends every member back through the consent interstitial — not something
 * to do by accident while changing a cap.
 */
export async function setTermsVersion(
  version: string,
): Promise<Result<AppLimits>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("set_terms_version", {
    p_terms_version: version,
  });

  if (error) return fail("set_terms_version", error);

  return { status: "ok", data: data as AppLimits };
}
