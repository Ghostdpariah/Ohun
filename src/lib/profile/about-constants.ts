/**
 * The closed sets and limits of the "About you" fields (migration 0037). They mirror
 * the CHECK constraints on profiles, so if one changes, change both:
 *
 *   level          profiles_level_known
 *   music_skills   profiles_music_skills_known, _max and _distinct
 *   prompt_key     profiles_prompt_key_known (and profiles_prompt_pair: key and answer
 *                  are both set or both null)
 *   course         profiles_course_shape (free text, 1 to 60)
 *   prompt_answer  profiles_prompt_answer_shape (1 to 120)
 *
 * Safe to import from client components: no secrets, no server-only deps. A file that
 * is "use server" must not export these, and nothing here is async.
 */

export const LEVELS = [
  "100L",
  "200L",
  "300L",
  "400L",
  "500L",
  "600L",
  "Postgraduate",
] as const;

export type Level = (typeof LEVELS)[number];

export function isLevel(value: unknown): value is Level {
  return typeof value === "string" && (LEVELS as readonly string[]).includes(value);
}

export const MUSIC_SKILLS = [
  "Sing",
  "Rap",
  "Produce",
  "DJ",
  "Guitar",
  "Keys",
  "Drums",
  "Write songs",
  "Just listen",
] as const;

export type MusicSkill = (typeof MUSIC_SKILLS)[number];

/** Mirrors profiles_music_skills_max. */
export const MAX_MUSIC_SKILLS = 4;

export function isMusicSkill(value: unknown): value is MusicSkill {
  return (
    typeof value === "string" && (MUSIC_SKILLS as readonly string[]).includes(value)
  );
}

/** The keys are what the database stores; the text is what a person sees. */
export const PROMPT_KEYS = [
  "party_song",
  "overnight_queue",
  "underrated_song",
  "teach_me",
] as const;

export type PromptKey = (typeof PROMPT_KEYS)[number];

export const PROMPT_TEXT: Record<PromptKey, string> = {
  party_song: "The song I’d play to start a party…",
  overnight_queue: "An artist I’d queue overnight to see…",
  underrated_song: "My most underrated song…",
  teach_me: "Teach me about…",
};

export function isPromptKey(value: unknown): value is PromptKey {
  return (
    typeof value === "string" && (PROMPT_KEYS as readonly string[]).includes(value)
  );
}

/** Mirrors profiles_course_shape. */
export const MAX_COURSE = 60;

/** Mirrors profiles_prompt_answer_shape. */
export const MAX_PROMPT_ANSWER = 120;

/** The form's field names, shared by the form and its action. */
export const ABOUT_FIELDS = {
  course: "course",
  level: "level",
  /** Repeated once per chosen skill. */
  skill: "skill",
  promptKey: "prompt_key",
  promptAnswer: "prompt_answer",
  /** "onboarding" when the form is the optional step after taste; compared, never used. */
  next: "next",
} as const;

export const ABOUT_NEXT_ONBOARDING = "onboarding";
