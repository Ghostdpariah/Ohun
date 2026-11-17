"use server";

import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { logServerError } from "@/lib/log";
import { removeAllMyFiles } from "@/lib/account/files";
import {
  DELETE_CONFIRM_WORD,
  DELETE_FIELDS,
} from "@/lib/account/constants";
import { referralMessage } from "@/lib/referrals/messages";

/**
 * Deletes the signed-in member's own account, in the order 0036's header gives:
 *
 *   1. prepare_account_deletion('DELETE')   the guards, then an artist's tracks go
 *   2. remove every file in their own folder in avatars, audio and covers, then
 *      list again to prove nothing is left
 *   3. delete_my_account('DELETE')          the guards again, then the auth user,
 *                                           which runs every cascade
 *   4. sign out, and send them to /account-deleted
 *
 * There is no service key. Steps 1 and 3 are functions that can only name auth.uid();
 * step 2 runs under the member's own session and the storage policies, which is why it
 * has to come BEFORE step 3 (after it there is no session) and AFTER step 1 (the audio
 * and covers policies refuse a file a track still points at).
 *
 * ---- what a failure leaves ---------------------------------------------------------
 *
 *   in step 1  nothing changed: a guard refused before it deleted anything.
 *   in step 2  an artist's tracks are already gone and the account is not; files may be
 *              partly removed. Every step is safe to repeat, and the sentence says so.
 *   in step 3  the files are gone and the account is not (a guard that fired in the
 *              moment between the steps, or the database). Safe to repeat.
 *
 * The member typed DELETE on the screen and the database requires the same word, so
 * this is the second check of three. Nothing it returns carries an id or a path.
 *
 * "use server": only async functions are exported. The closed sets are in
 * @/lib/account/constants.
 */

export type DeleteAccountState =
  | { status: "idle" }
  | { status: "error"; title: string; message: string };

type RpcError = { code?: string | null; message?: string | null };
type DeleteError = Extract<DeleteAccountState, { status: "error" }>;

function refusal(error: RpcError): DeleteError {
  // The one refusal whose generic words ("remove this one") read wrongly here.
  if (error.message?.trim() === "last_admin") {
    return {
      status: "error",
      title: "You are the only admin",
      message:
        "Make somebody else an admin first (Settings, Admin, Team), then come back and delete your account.",
    };
  }

  const copy = referralMessage(error);

  return { status: "error", title: copy.title, message: copy.body };
}

export async function deleteAccount(
  _previous: DeleteAccountState,
  formData: FormData,
): Promise<DeleteAccountState> {
  const user = await getCurrentUser();

  if (!user) redirect("/signup");

  const typed = String(formData.get(DELETE_FIELDS.confirm) ?? "").trim();

  if (typed !== DELETE_CONFIRM_WORD) {
    return refusal({ message: "confirmation_required" });
  }

  const supabase = await createClient();

  // ---- 1. the guards, and an artist's track rows --------------------------------
  const prepared = await supabase.rpc("prepare_account_deletion", {
    p_confirm: typed,
  });

  if (prepared.error) {
    logServerError("account:prepare", prepared.error);
    return refusal(prepared.error);
  }

  // ---- 2. the files ---------------------------------------------------------------
  const files = await removeAllMyFiles(supabase, user.id);

  if (!files.ok) {
    logServerError("account:files", {
      code: files.reason,
      message: "could not remove every file",
    });

    return {
      status: "error",
      title: "We could not remove all your files",
      message:
        "Your account has not been deleted yet. If you uploaded music, those tracks are already gone. It is safe to try again.",
    };
  }

  // ---- 3. the account -------------------------------------------------------------
  const deleted = await supabase.rpc("delete_my_account", {
    p_confirm: typed,
  });

  if (deleted.error) {
    logServerError("account:delete", deleted.error);

    // Under review, or the only admin, appearing between the two steps: say so.
    const state = refusal(deleted.error);

    return state.title === "Something went wrong"
      ? {
          status: "error",
          title: state.title,
          message:
            "Your files are gone but your account has not been deleted yet. It is safe to try again.",
        }
      : state;
  }

  // ---- 4. leave ------------------------------------------------------------------
  try {
    // The session belongs to a user that no longer exists: this clears the cookies.
    await supabase.auth.signOut();
  } catch {
    // Nothing to do. The token names nobody, so every function refuses it.
  }

  redirect("/account-deleted");
}
