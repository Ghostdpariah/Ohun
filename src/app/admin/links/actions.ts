"use server";

import { revalidatePath } from "next/cache";
import {
  ADMIN_FIELDS,
  CAP_MAX,
  CAP_MIN,
  CONTROL_CHARS,
  LABEL_MAX_LENGTH,
  SLUG_MAX_LENGTH,
  SLUG_MIN_LENGTH,
  SLUG_PATTERN,
  normaliseSlug,
} from "@/lib/referrals/constants";
import {
  fromDb,
  invalid,
  parseCount,
  parseLinkId,
  refuse,
  text,
  type AdminState,
} from "@/lib/referrals/admin-form";
import {
  createCampaignLink,
  setLinkActive,
  setLinkCap,
} from "@/lib/referrals/queries";

export type { AdminState };

/**
 * The three writes behind /admin/links, all manager-level. The two admin-only
 * writes (the campus limits and the terms version) are in
 * src/app/admin/limits/actions.ts, on a page a manager never sees.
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

const PATH = "/admin/links";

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
