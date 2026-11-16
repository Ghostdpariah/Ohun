"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { logServerError } from "@/lib/log";
import {
  HANDLE_FIELDS,
  HANDLES_SAVED_PARAM,
  HANDLES_SAVED_VALUE,
  handlesReturnPath,
  normaliseInstagram,
  normaliseWhatsapp,
} from "@/lib/matches/handles";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";

/**
 * The one write behind /profile/handles.
 *
 * The handles are normalised here with the same functions the form uses, so
 * what the form shows as accepted is what this accepts, and the database's own
 * patterns (0027) are the third check behind both. Nothing is saved unless BOTH
 * values are fine: half a save would leave somebody believing a number was
 * stored that was not.
 *
 * Empty is a real answer. A blank field stores null, and "Clear both" stores
 * null for both, which is how somebody withdraws a handle.
 *
 * profiles_update_own (0001) limits the write to the caller's own row, and the
 * column grant from 0027 limits it to these two columns, so the update below
 * cannot touch anything else even if it tried.
 *
 * ---- why a successful save redirects ------------------------------------
 *
 * Staying on the form after a save leaves somebody on a page that has done its
 * job. A save returns to where they came from, /matches if the link carried
 * from=matches and /profile otherwise, and the page it lands on says "Handles
 * saved" for the closed value saved=handles.
 *
 * The destination is chosen by handlesReturnPath(), which maps the one known
 * word to one of two literal paths and everything else to /profile. The form
 * field is compared and never used as a target, so this cannot be turned into
 * an open redirect however the field is tampered with.
 *
 * Errors do NOT redirect. They stay on the page under the field, so the typed
 * values and the message are still there.
 */

export type HandlesState =
  | { status: "idle" }
  | {
      status: "error";
      field: "whatsapp" | "instagram" | "form";
      message: string;
    };

export async function saveHandles(
  _previous: HandlesState,
  formData: FormData,
): Promise<HandlesState> {
  const supabase = await createClient();

  const user = await getCurrentUser();

  if (!user) {
    return {
      status: "error",
      field: "form",
      message: "Your session expired. Sign in again.",
    };
  }

  let whatsapp: string | null = null;
  let instagram: string | null = null;

  if (formData.get(HANDLE_FIELDS.intent) !== "clear") {
    const wa = normaliseWhatsapp(
      String(formData.get(HANDLE_FIELDS.whatsapp) ?? ""),
    );

    if (!wa.ok) {
      return {
        status: "error",
        field: "whatsapp",
        message: "Start with + and your country code, like +2348031234567.",
      };
    }

    const ig = normaliseInstagram(
      String(formData.get(HANDLE_FIELDS.instagram) ?? ""),
    );

    if (!ig.ok) {
      return {
        status: "error",
        field: "instagram",
        message: "Letters, numbers, dots and underscores. Up to 30.",
      };
    }

    whatsapp = wa.value;
    instagram = ig.value;
  }

  const { error } = await supabase
    .from("profiles")
    .update({ whatsapp, instagram })
    .eq("id", user.id);

  if (error) {
    logServerError("handles:update", error);

    return {
      status: "error",
      field: "form",
      message: "We could not save that. Try again.",
    };
  }

  // The profile row that says which handles are set, and /matches, whose
  // "add WhatsApp or Instagram" banner has to disappear.
  revalidatePath("/profile");
  revalidatePath("/matches");

  // Last statement, in no try block: redirect() works by throwing.
  redirect(
    `${handlesReturnPath(formData.get(HANDLE_FIELDS.from))}?${HANDLES_SAVED_PARAM}=${HANDLES_SAVED_VALUE}`,
  );
}
