"use server";

import { revalidatePath } from "next/cache";
import { setAdminRole, setManagerRole } from "@/lib/artists/admin";
import { TEAM_FIELDS, isTeamRole } from "@/lib/artists/constants";
import { REFERRAL_ERRORS, referralMessage } from "@/lib/referrals/messages";

/**
 * The one write behind /admin/team, serving both controls.
 *
 * The add form and a row's toggle do the same thing — set one role on one
 * address — so they share this action rather than having one each. The only
 * difference is where the values come from: the form has a field for the
 * address and sends enabled=1, a toggle has it in a hidden field and sends the
 * opposite of what the row currently shows.
 *
 * No role check here. set_manager() and set_admin() raise admin_only (P0027)
 * themselves, and set_admin() also raises last_admin (P0044) for a change that
 * would leave the campus with no admin at all — both against profiles rows the
 * caller cannot read. This action could not enforce either: the anon key is
 * public, so it is as reachable as any other endpoint.
 *
 * ---- the address ---------------------------------------------------------
 *
 * It is validated here for the sentence, and normalised in the database rather
 * than here: set_manager() lowercases and trims before looking anything up, so
 * one place decides what "the same address" means.
 *
 * It never reaches a log. logServerError records the RPC's own error, which
 * names the refusal and not the arguments. Postgres MAY put the address in its
 * statement log on a failing call — that is noted in 0024 beside the function,
 * where it is true, rather than pretended away here.
 */

export type TeamState =
  | { status: "idle" }
  | { status: "saved"; message: string }
  | { status: "error"; title: string; message: string };

const PATH = "/admin/team";

/** Deliberately loose: the database decides, this only shapes the refusal. */
const EMAIL = /^[^@\s]+@[^@\s]+$/;

function refuse(key: keyof typeof REFERRAL_ERRORS): TeamState {
  return {
    status: "error",
    title: REFERRAL_ERRORS[key].title,
    message: REFERRAL_ERRORS[key].body,
  };
}

export async function changeRole(
  _previous: TeamState,
  formData: FormData,
): Promise<TeamState> {
  const email = String(formData.get(TEAM_FIELDS.email) ?? "").trim();

  if (email.length < 3 || email.length > 254 || !EMAIL.test(email)) {
    return refuse("invalid_email");
  }

  const role = formData.get(TEAM_FIELDS.role);
  if (!isTeamRole(role)) return refuse("unknown");

  /*
    "1" or "0", never presence. A checkbox is absent from the payload when
    unticked, which cannot express "take this role away" — and a toggle has to
    send both directions from one button.
  */
  const raw = String(formData.get(TEAM_FIELDS.enabled) ?? "");
  if (raw !== "1" && raw !== "0") return refuse("unknown");

  const enabled = raw === "1";

  const result =
    role === "admin"
      ? await setAdminRole(email, enabled)
      : await setManagerRole(email, enabled);

  if (result.status === "error") {
    const copy = referralMessage(result.error);
    return { status: "error", title: copy.title, message: copy.body };
  }

  revalidatePath(PATH);

  /*
    The name comes back from the function, so the confirmation can say who was
    changed without this action ever having read the profiles table.

    A null row cannot happen — both functions return the row they just updated
    — but saying "saved" without a name beats asserting one that is not there.
  */
  const name = result.data?.display_name ?? null;
  const who = name ?? "That member";

  if (role === "admin") {
    return {
      status: "saved",
      message: enabled
        ? `${who} is an admin.`
        : `${who} is not an admin any more.`,
    };
  }

  return {
    status: "saved",
    message: enabled
      ? `${who} is a manager.`
      : `${who} is not a manager any more.`,
  };
}
