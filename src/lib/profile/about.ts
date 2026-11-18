import "server-only";

import { cache } from "react";
import { logServerError } from "@/lib/log";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";

/**
 * The member's own About-you fields (migration 0037): course, level, music skills, prompt.
 *
 * Read in their own query and NOT through the shared profile select list
 * (src/lib/schema-contract.ts), on purpose: those columns exist only once 0037 is applied,
 * and a select that names a missing column fails the whole page. Here a missing column
 * (42703) is the answer "not available yet", and everything else on the screen carries on.
 * Once 0037 is applied and confirmed, the columns can move into the contract.
 *
 * profiles_select_own (0001) limits this to the caller's own row.
 */

export type MyProfileSummary =
  | {
      status: "ok";
      displayName: string;
      course: string | null;
      level: string | null;
      musicSkills: string[];
      promptKey: string | null;
      promptAnswer: string | null;
      /** False when the database has no About-you columns yet (0037 not applied). */
      available: boolean;
    }
  | { status: "error" };

type Row = {
  display_name: string;
  course?: string | null;
  level?: string | null;
  music_skills?: string[] | null;
  prompt_key?: string | null;
  prompt_answer?: string | null;
};

export const getMyProfileSummary = cache(async (): Promise<MyProfileSummary> => {
  const user = await getCurrentUser();

  if (!user) return { status: "error" };

  const supabase = await createClient();

  const full = await supabase
    .from("profiles")
    .select("display_name,course,level,music_skills,prompt_key,prompt_answer")
    .eq("id", user.id)
    .maybeSingle();

  if (!full.error) {
    const row = full.data as Row | null;

    if (!row) return { status: "error" };

    return {
      status: "ok",
      displayName: row.display_name,
      course: row.course ?? null,
      level: row.level ?? null,
      musicSkills: row.music_skills ?? [],
      promptKey: row.prompt_key ?? null,
      promptAnswer: row.prompt_answer ?? null,
      available: true,
    };
  }

  // 42703: a column does not exist, which is 0037 not applied. Ask for the name alone.
  if (full.error.code === "42703") {
    const basic = await supabase
      .from("profiles")
      .select("display_name")
      .eq("id", user.id)
      .maybeSingle();

    const row = basic.data as { display_name: string } | null;

    if (basic.error || !row) {
      if (basic.error) logServerError("about:display_name", basic.error);
      return { status: "error" };
    }

    return {
      status: "ok",
      displayName: row.display_name,
      course: null,
      level: null,
      musicSkills: [],
      promptKey: null,
      promptAnswer: null,
      available: false,
    };
  }

  logServerError("about:profile", full.error);

  return { status: "error" };
});
