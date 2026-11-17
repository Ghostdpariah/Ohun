"use server";

import { revalidatePath } from "next/cache";
import {
  setAdminRole,
  setManagerNotifications,
  setManagerRole,
  type RoleChange,
} from "@/lib/artists/admin";
import {
  TEAM_FIELDS,
  isTeamMode,
  isTeamRole,
  type TeamRole,
} from "@/lib/artists/constants";
import { REFERRAL_ERRORS, referralMessage } from "@/lib/referrals/messages";

/**
 * The one write behind /admin/team, serving the row control and the add form.
 *
 * A person has ONE role on this screen (member, manager or admin), and this turns
 * "end up with this role" into the two functions the database has, set_manager()
 * and set_admin(), which set two independent flags. An admin is a manager whether
 * or not the manager flag is set (0018), so the manager flag is ignored when the
 * target is admin and cleared when the target is member.
 *
 *   set  member    set_admin(false), then set_manager(false)
 *   set  manager   set_manager(true), then set_admin(false)
 *   set  admin     set_admin(true), and the manager flag is left alone
 *   add  manager   set_manager(true), and an admin is NEVER demoted by it
 *   add  admin     set_admin(true)
 *
 * ---- order, because two of these are two calls ------------------------------
 *
 * They are not one transaction, and no SQL was added to make them one. Each pair
 * is ordered so that a failure between the calls leaves the person with the MORE
 * access they had, never less: an admin made a manager gets the manager flag
 * first, and only then loses admin; an admin made a member loses admin first,
 * because set_admin() is the one that can refuse (last_admin, P0044) and a refusal
 * must leave everything exactly as it was.
 *
 * set_admin(false) on somebody who is not an admin is a quiet no-op (0024), which
 * is what lets "member" and "manager" run it unconditionally without reading the
 * person's current flags: nothing here trusts a flag sent by the browser.
 *
 * ---- no role check here ---------------------------------------------------
 *
 * set_manager() and set_admin() raise admin_only (P0027) themselves, and
 * set_admin() also raises last_admin (P0044) for a change that would leave the
 * campus with no admin at all, both against profiles rows the caller cannot
 * read. This action could not enforce either: the anon key is public, so it is as
 * reachable as any other endpoint.
 *
 * ---- the address ----------------------------------------------------------
 *
 * Validated here for the sentence, and normalised in the database rather than
 * here: set_manager() lowercases and trims before looking anything up, so one
 * place decides what "the same address" means. It never reaches a log.
 * logServerError records the RPC's own error, which names the refusal and not
 * the arguments.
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

type Step = Awaited<ReturnType<typeof setAdminRole>>;

function failed(step: Step): TeamState | null {
  if (step.status !== "error") return null;

  const copy = referralMessage(step.error);

  return { status: "error", title: copy.title, message: copy.body };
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
  const mode = formData.get(TEAM_FIELDS.mode);

  if (!isTeamRole(role) || !isTeamMode(mode)) return refuse("unknown");

  // Adding is only ever raising. "Add as member" is meaningless, and is how a
  // typo would quietly strip somebody's roles.
  if (mode === "add" && role === "member") return refuse("unknown");

  let last: RoleChange | null = null;

  if (mode === "add") {
    const step =
      role === "admin"
        ? await setAdminRole(email, true)
        : await setManagerRole(email, true);

    const refusal = failed(step);
    if (refusal) return refusal;

    last = step.status === "ok" ? step.data : null;

    revalidatePath(PATH);

    const who = last?.display_name ?? "That member";

    // Adding an admin "as manager" changes nothing and must not claim it did.
    if (role === "manager" && last?.is_admin) {
      return {
        status: "saved",
        message: `${who} is already an admin, which includes everything a manager can do.`,
      };
    }

    return {
      status: "saved",
      message: role === "admin" ? `${who} is an admin.` : `${who} is a manager.`,
    };
  }

  // ---- set: end up with exactly this role -----------------------------------
  const steps: Array<() => Promise<Step>> =
    role === "admin"
      ? [() => setAdminRole(email, true)]
      : role === "manager"
        ? [() => setManagerRole(email, true), () => setAdminRole(email, false)]
        : [() => setAdminRole(email, false), () => setManagerRole(email, false)];

  for (const run of steps) {
    const step = await run();

    const refusal = failed(step);
    if (refusal) {
      // A refusal halfway leaves what the order guarantees (see above), and the
      // page is re-read so the row shows what is true now.
      revalidatePath(PATH);
      return refusal;
    }

    last = step.status === "ok" ? step.data : last;
  }

  revalidatePath(PATH);

  /*
    The name comes back from the function, so the confirmation can say who was
    changed without this action ever having read the profiles table.

    A null row cannot happen: both functions return the row they just updated.
    Saying "saved" without a name beats asserting one that is not there.
  */
  const who = last?.display_name ?? "That member";

  const sentence: Record<TeamRole, string> = {
    member: `${who} no longer has a role.`,
    manager: `${who} is a manager.`,
    admin: `${who} is an admin.`,
  };

  return { status: "saved", message: sentence[role] };
}

/**
 * The on/off switch for the application and report emails (0035), one per person.
 *
 * The row's form sends the state the switch should END UP in, so a double tap sends
 * the same value twice instead of flipping it back. set_manager_notifications() is
 * the authority: admins only (admin_only), the target must hold a role (not_on_team),
 * and turning on or off twice is fine. This action checks the shape for the sentence
 * and nothing more, like changeRole().
 */
export async function changeNotifications(
  _previous: TeamState,
  formData: FormData,
): Promise<TeamState> {
  const email = String(formData.get(TEAM_FIELDS.email) ?? "").trim();

  if (email.length < 3 || email.length > 254 || !EMAIL.test(email)) {
    return refuse("invalid_email");
  }

  const wanted = formData.get(TEAM_FIELDS.notifications);

  if (wanted !== "on" && wanted !== "off") return refuse("unknown");

  const step = await setManagerNotifications(email, wanted === "on");

  const refusal = failed(step as Step);
  if (refusal) {
    revalidatePath(PATH);
    return refusal;
  }

  revalidatePath(PATH);

  const who = step.status === "ok" ? step.data?.display_name : null;

  return {
    status: "saved",
    message:
      wanted === "on"
        ? `${who ?? "They"} will get the emails.`
        : `${who ?? "They"} will not get the emails.`,
  };
}
