"use server";

import { revalidatePath } from "next/cache";
import {
  ADMIN_FIELDS,
  CAP_MAX,
  CAP_MIN,
  CONTROL_CHARS,
  LABEL_MAX_LENGTH,
  LIMIT_RANGES,
  SLUG_MAX_LENGTH,
  SLUG_MIN_LENGTH,
  SLUG_PATTERN,
  TERMS_VERSION_MAX_LENGTH,
  UUID_PATTERN,
  normaliseSlug,
  type AdminFieldName,
} from "@/lib/referrals/constants";
import { REFERRAL_ERRORS, referralMessage } from "@/lib/referrals/messages";
import {
  createCampaignLink,
  setLinkActive,
  setLinkCap,
  setTermsVersion,
  updateLimits,
} from "@/lib/referrals/queries";

/**
 * The five writes behind /admin/links.
 *
 * NONE of these re-checks the caller's role, on purpose. Every function they
 * call raises manager_only (P0026) or admin_only (P0027) itself, in Postgres,
 * against profiles rows the caller cannot read. Asking is_manager() here first
 * would add a round trip and a second place for the two checks to drift, and
 * it would still not be the boundary — the anon key is public, so a Server
 * Action is as reachable as any other endpoint. The page gate is navigation;
 * this is enforcement, and it lives in the database.
 *
 * Validation here is for the copy, not for safety. Each RPC validates the same
 * ranges again; checking them first is what turns 'invalid_link' into a
 * sentence naming the field the manager got wrong.
 */

export type AdminState =
  | { status: "idle" }
  | { status: "saved"; message: string }
  | {
      status: "error";
      title?: string;
      message: string;
      field?: AdminFieldName;
    };

const PATH = "/admin/links";

function text(formData: FormData, field: AdminFieldName): string {
  return String(formData.get(field) ?? "").trim();
}

function invalid(message: string, field?: AdminFieldName): AdminState {
  return { status: "error", message, field };
}

/** A named refusal from the shared map, so no page writes its own copy. */
function refuse(key: keyof typeof REFERRAL_ERRORS): AdminState {
  return {
    status: "error",
    title: REFERRAL_ERRORS[key].title,
    message: REFERRAL_ERRORS[key].body,
  };
}

function fromDb(error: {
  code?: string | null;
  message?: string | null;
}): AdminState {
  const copy = referralMessage(error);
  return { status: "error", title: copy.title, message: copy.body };
}

/**
 * Digits only, then the range.
 *
 * The regex comes first because Number("") is 0 and Number(" 12 ") is 12: a
 * parse-then-check would read an empty field as a cap of zero and send it on
 * to a function whose refusal the form cannot explain. Seven digits is more
 * than any ceiling here allows, and it stops a 40-character number string
 * reaching Number() at all.
 */
function parseCount(raw: string, min: number, max: number): number | null {
  if (!/^\d{1,7}$/.test(raw)) return null;

  const value = Number(raw);
  return value >= min && value <= max ? value : null;
}

function parseLinkId(formData: FormData): string | null {
  const id = text(formData, ADMIN_FIELDS.linkId);
  return UUID_PATTERN.test(id) ? id : null;
}

/**
 * One ceiling field, with the refusal it would produce. Shaped like the
 * parsers in src/lib/profile/validate.ts so a caller is `if (!x.ok) return
 * x.state;` — which keeps the five fields in saveLimits() below readable
 * without collecting them into an array and asserting its length.
 */
function count(
  formData: FormData,
  field: AdminFieldName,
  range: { min: number; max: number },
  noun: string,
): { ok: true; value: number } | { ok: false; state: AdminState } {
  const value = parseCount(text(formData, field), range.min, range.max);

  if (value === null) {
    return {
      ok: false,
      state: invalid(
        `${noun} must be a whole number between ${range.min} and ${range.max}.`,
        field,
      ),
    };
  }

  return { ok: true, value };
}

// ---------------------------------------------------------------------------
// create_campaign_link()
// ---------------------------------------------------------------------------
export async function createCampaign(
  _previous: AdminState,
  formData: FormData,
): Promise<AdminState> {
  const label = text(formData, ADMIN_FIELDS.label);
  const slug = normaliseSlug(text(formData, ADMIN_FIELDS.slug));
  const rawCap = text(formData, ADMIN_FIELDS.maxJoins);

  if (
    label.length < 1 ||
    label.length > LABEL_MAX_LENGTH ||
    CONTROL_CHARS.test(label)
  ) {
    return invalid(
      `A name is 1 to ${LABEL_MAX_LENGTH} characters.`,
      ADMIN_FIELDS.label,
    );
  }

  if (!SLUG_PATTERN.test(slug)) {
    return invalid(
      `A slug is ${SLUG_MIN_LENGTH} to ${SLUG_MAX_LENGTH} characters: ` +
        "lowercase letters, numbers and hyphens, starting with a letter or " +
        "number.",
      ADMIN_FIELDS.slug,
    );
  }

  // Blank means "use campaign_default_max_joins", which the function applies
  // when p_max_joins arrives null — which is why queries.ts passes null
  // explicitly rather than omitting the key. A typed value is range-checked
  // here so a typo reads as a sentence.
  let cap: number | null = null;

  if (rawCap.length > 0) {
    cap = parseCount(rawCap, CAP_MIN, CAP_MAX);

    if (cap === null) {
      return invalid(
        `Places must be a whole number between ${CAP_MIN} and ${CAP_MAX}, or ` +
          "left blank for the campaign default.",
        ADMIN_FIELDS.maxJoins,
      );
    }
  }

  const result = await createCampaignLink({ label, slug, maxJoins: cap });

  if (result.status === "error") return fromDb(result.error);

  revalidatePath(PATH);

  // The insert committed, so this is a success even in the impossible case
  // where the narrowed row did not come back. Reporting a failure would be a
  // lie about a link that now exists, and the list below is about to show it.
  return { status: "saved", message: "Created. It is live now." };
}

// ---------------------------------------------------------------------------
// set_link_active()
// ---------------------------------------------------------------------------
export async function toggleActive(
  _previous: AdminState,
  formData: FormData,
): Promise<AdminState> {
  const linkId = parseLinkId(formData);
  if (!linkId) return refuse("link_not_found");

  // "1" or "0", never presence. A checkbox is absent from the payload when
  // unticked, which cannot express "switch this off" — and this control has to
  // send both directions from the same button.
  const raw = text(formData, ADMIN_FIELDS.active);
  if (raw !== "1" && raw !== "0") return refuse("invalid_link");

  const active = raw === "1";

  const result = await setLinkActive(linkId, active);

  if (result.status === "error") return fromDb(result.error);

  revalidatePath(PATH);

  // Switching off takes effect immediately where it counts, and up to thirty
  // seconds later on the join page itself. That is deliberate: the per-slug
  // status cache ages out rather than being invalidated from here (see
  // status-cache.ts), so a link just switched off can still RENDER its form
  // for a moment. Nobody gets through it — the join action re-reads the status
  // with forceFresh before sending any email, so the submit refuses.
  return {
    status: "saved",
    message: active
      ? "Switched on."
      : "Switched off. It stops taking joins immediately.",
  };
}

// ---------------------------------------------------------------------------
// set_link_cap()
// ---------------------------------------------------------------------------
export async function changeCap(
  _previous: AdminState,
  formData: FormData,
): Promise<AdminState> {
  const linkId = parseLinkId(formData);
  if (!linkId) return refuse("link_not_found");

  const cap = parseCount(text(formData, ADMIN_FIELDS.maxJoins), CAP_MIN, CAP_MAX);

  if (cap === null) {
    return invalid(
      `A whole number between ${CAP_MIN} and ${CAP_MAX}.`,
      ADMIN_FIELDS.maxJoins,
    );
  }

  const result = await setLinkCap(linkId, cap);

  if (result.status === "error") return fromDb(result.error);

  revalidatePath(PATH);

  // Worth saying, because it is the one thing about this control that is not
  // obvious: a hand-set cap stops tracking the kind default, so update_limits()
  // will skip this link from now on (0018).
  return {
    status: "saved",
    message: `Now ${cap} places. This link no longer follows the default for its kind.`,
  };
}

// ---------------------------------------------------------------------------
// update_limits() — admin only
// ---------------------------------------------------------------------------
export async function saveLimits(
  _previous: AdminState,
  formData: FormData,
): Promise<AdminState> {
  // p_signups_open is nullable in SQL, where null means "leave the switch
  // alone". This form never uses that: it is prefilled from get_limits() and
  // submits every field, so there is no field it is trying not to touch. The
  // null case is there for a caller changing one number in isolation, which
  // this screen is not.
  const signupsOpen = formData.get(ADMIN_FIELDS.signupsOpen) !== null;

  const members = count(
    formData,
    ADMIN_FIELDS.maxMembers,
    LIMIT_RANGES.maxMembers,
    "Members",
  );
  if (!members.ok) return members.state;

  const perDay = count(
    formData,
    ADMIN_FIELDS.maxJoinsPerDay,
    LIMIT_RANGES.maxJoinsPerDay,
    "Joins per day",
  );
  if (!perDay.ok) return perDay.state;

  const memberDefault = count(
    formData,
    ADMIN_FIELDS.memberLinkMaxJoins,
    LIMIT_RANGES.memberLinkMaxJoins,
    "The member link default",
  );
  if (!memberDefault.ok) return memberDefault.state;

  const artistDefault = count(
    formData,
    ADMIN_FIELDS.artistLinkMaxJoins,
    LIMIT_RANGES.artistLinkMaxJoins,
    "The artist link default",
  );
  if (!artistDefault.ok) return artistDefault.state;

  const campaignDefault = count(
    formData,
    ADMIN_FIELDS.campaignDefaultMaxJoins,
    LIMIT_RANGES.campaignDefaultMaxJoins,
    "The campaign default",
  );
  if (!campaignDefault.ok) return campaignDefault.state;

  const result = await updateLimits({
    signupsOpen,
    maxMembers: members.value,
    maxJoinsPerDay: perDay.value,
    memberLinkMaxJoins: memberDefault.value,
    artistLinkMaxJoins: artistDefault.value,
    campaignDefaultMaxJoins: campaignDefault.value,
  });

  if (result.status === "error") return fromDb(result.error);

  revalidatePath(PATH);

  return {
    status: "saved",
    message: signupsOpen
      ? "Saved. Sign-ups are open."
      : "Saved. Sign-ups are paused — no link will let anybody in.",
  };
}

// ---------------------------------------------------------------------------
// set_terms_version() — admin only
// ---------------------------------------------------------------------------
export async function saveTermsVersion(
  _previous: AdminState,
  formData: FormData,
): Promise<AdminState> {
  const version = text(formData, ADMIN_FIELDS.termsVersion);
  const current = text(formData, ADMIN_FIELDS.currentTermsVersion);

  if (
    version.length < 1 ||
    version.length > TERMS_VERSION_MAX_LENGTH ||
    CONTROL_CHARS.test(version)
  ) {
    return invalid(
      `A version is 1 to ${TERMS_VERSION_MAX_LENGTH} characters and cannot be blank.`,
      ADMIN_FIELDS.termsVersion,
    );
  }

  // A no-op publish would still stamp app_settings.updated_at and still read
  // as a decision on the screen, so it is refused. This compares against a
  // hidden field, which is client-supplied like every other field: it is a
  // convenience to stop a pointless write, not a guard. The cost of it being
  // wrong is one stamped timestamp.
  if (current.length > 0 && version === current) {
    return invalid(
      "That is already the published version. Change the wording at /terms " +
        "first, then publish under a new version.",
      ADMIN_FIELDS.termsVersion,
    );
  }

  const result = await setTermsVersion(version);

  if (result.status === "error") return fromDb(result.error);

  revalidatePath(PATH);

  // Nothing to invalidate. terms-cache.ts holds the version for 60 seconds per
  // server process with no invalidation, on purpose: a member who should be
  // re-prompted is not, for under a minute, and then is. A cache that needs
  // invalidating is a cache that can be left un-invalidated — see that file.
  return {
    status: "saved",
    message: `Published ${version}. Every member is asked to agree again within a minute.`,
  };
}
