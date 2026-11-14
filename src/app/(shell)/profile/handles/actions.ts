"use server";

import { revalidatePath } from "next/cache";
import { logServerError } from "@/lib/log";
import {
  HANDLE_FIELDS,
  normaliseInstagram,
  normaliseWhatsapp,
} from "@/lib/matches/handles";
import { createClient } from "@/lib/supabase/server";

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
 */

export type HandlesState =
  | { status: "idle" }
  | { status: "saved"; whatsapp: string | null; instagram: string | null }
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

  const {
    data: { user },
  } = await supabase.auth.getUser();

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

  // The profile row that says which handles are set.
  revalidatePath("/profile");

  return { status: "saved", whatsapp, instagram };
}
