"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { logServerError } from "@/lib/log";
import {
  ABOUT_FIELDS,
  ABOUT_NEXT_ONBOARDING,
  MAX_COURSE,
  MAX_MUSIC_SKILLS,
  MAX_PROMPT_ANSWER,
  isLevel,
  isMusicSkill,
  isPromptKey,
} from "@/lib/profile/about-constants";
import { CONTROL_CHARS } from "@/lib/referrals/constants";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";

/**
 * The one write behind "About you", on its own page and as the optional step after taste.
 *
 * Everything here is optional, and an empty field is a real answer that stores null: that is
 * how somebody removes a course or a prompt. Every closed set and length is checked first
 * for the sentence; the CHECK constraints of 0037 are the second check, and the column-level
 * grants limit the update to exactly these five columns on the member's own row.
 *
 * Nothing else is saved if anything is refused. A prompt is its key AND its answer or
 * neither (the database says the same), so one without the other is refused here with a
 * sentence rather than stored half.
 *
 * Where a successful save goes is chosen by comparing one hidden word to a constant, never by
 * using it: "onboarding" continues to the photo step, anything else returns to /profile.
 *
 * "use server": only async functions are exported; the closed sets are in
 * @/lib/profile/about-constants.
 */

export type AboutState =
  | { status: "idle" }
  | { status: "error"; message: string };

function fail(message: string): AboutState {
  return { status: "error", message };
}

export async function saveAbout(
  _previous: AboutState,
  formData: FormData,
): Promise<AboutState> {
  const user = await getCurrentUser();

  if (!user) return fail("Your session expired. Sign in again.");

  const rawCourse = String(formData.get(ABOUT_FIELDS.course) ?? "").trim();

  if (rawCourse.length > MAX_COURSE) {
    return fail(`Your course can be up to ${MAX_COURSE} characters.`);
  }

  if (CONTROL_CHARS.test(rawCourse)) {
    return fail("Your course cannot contain line breaks or special characters.");
  }

  const course = rawCourse === "" ? null : rawCourse;

  const rawLevel = String(formData.get(ABOUT_FIELDS.level) ?? "");

  if (rawLevel !== "" && !isLevel(rawLevel)) return fail("Pick a level from the list.");

  const level = rawLevel === "" ? null : rawLevel;

  const skills = [
    ...new Set(
      formData.getAll(ABOUT_FIELDS.skill).map((value) => String(value)),
    ),
  ];

  if (!skills.every(isMusicSkill)) return fail("Pick skills from the list.");

  if (skills.length > MAX_MUSIC_SKILLS) {
    return fail(`Pick up to ${MAX_MUSIC_SKILLS} skills.`);
  }

  const rawKey = String(formData.get(ABOUT_FIELDS.promptKey) ?? "");
  const answer = String(formData.get(ABOUT_FIELDS.promptAnswer) ?? "").trim();

  if (rawKey !== "" && !isPromptKey(rawKey)) return fail("Pick a prompt from the list.");

  if (rawKey === "" && answer !== "") {
    return fail("Pick a prompt for your answer, or clear the answer.");
  }

  if (rawKey !== "" && answer === "") {
    return fail("Write an answer to your prompt, or choose no prompt.");
  }

  if (answer.length > MAX_PROMPT_ANSWER) {
    return fail(`Your answer can be up to ${MAX_PROMPT_ANSWER} characters.`);
  }

  if (CONTROL_CHARS.test(answer)) {
    return fail("Your answer cannot contain line breaks or special characters.");
  }

  const supabase = await createClient();

  const { error } = await supabase
    .from("profiles")
    .update({
      course,
      level,
      music_skills: skills,
      prompt_key: rawKey === "" ? null : rawKey,
      prompt_answer: rawKey === "" ? null : answer,
    })
    .eq("id", user.id);

  if (error) {
    logServerError("about:save", error);

    // 42703: the columns do not exist yet (0037 not applied).
    return fail(
      error.code === "42703"
        ? "About you is not available yet. Please try again later."
        : "That did not save. Please try again.",
    );
  }

  revalidatePath("/profile");

  const onboarding =
    String(formData.get(ABOUT_FIELDS.next) ?? "") === ABOUT_NEXT_ONBOARDING;

  // Last statement, in no try block: redirect() works by throwing.
  redirect(onboarding ? "/profile?step=photo" : "/profile");
}
