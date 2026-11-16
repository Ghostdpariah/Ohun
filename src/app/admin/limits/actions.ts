"use server";

import { revalidatePath } from "next/cache";
import {
  ADMIN_FIELDS,
  CONTROL_CHARS,
  LIMIT_RANGES,
  TERMS_VERSION_MAX_LENGTH,
} from "@/lib/referrals/constants";
import {
  count,
  fromDb,
  invalid,
  text,
  type AdminState,
} from "@/lib/referrals/admin-form";
import { setTermsVersion, updateLimits } from "@/lib/referrals/queries";

/**
 * The two ADMIN-ONLY writes: the campus limits (with the sign-ups switch) and the
 * terms version. They used to sit in src/app/admin/links/actions.ts, on a page
 * managers use; they have a page of their own now, /admin/limits, which a manager
 * is never shown.
 *
 * Like every admin action, neither re-checks the caller's role: update_limits()
 * and set_terms_version() raise admin_only (P0027) themselves, in Postgres, so a
 * manager who called one of these some other way gets that refusal rendered as
 * copy and nothing changes. The page gate is navigation; the database is the
 * boundary.
 *
 * What a save revalidates: this page, the links page (which shows the limits as
 * facts) and the hub (which shows whether sign-ups are open).
 */

const PATHS = ["/admin/limits", "/admin/links", "/admin"] as const;

function revalidateAll(): void {
  for (const path of PATHS) revalidatePath(path);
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

  revalidateAll();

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

  revalidateAll();

  // Nothing to invalidate. terms-cache.ts holds the version for 60 seconds per
  // server process with no invalidation, on purpose: a member who should be
  // re-prompted is not, for under a minute, and then is. A cache that needs
  // invalidating is a cache that can be left un-invalidated — see that file.
  return {
    status: "saved",
    message: `Published ${version}. Every member is asked to agree again within a minute.`,
  };
}
