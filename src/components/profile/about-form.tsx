"use client";

import Link from "next/link";
import { useActionState, useState } from "react";
import { saveAbout, type AboutState } from "@/app/(shell)/profile/about/actions";
import { Input } from "@/components/ui/input";
import {
  ABOUT_FIELDS,
  ABOUT_NEXT_ONBOARDING,
  LEVELS,
  MAX_COURSE,
  MAX_MUSIC_SKILLS,
  MAX_PROMPT_ANSWER,
  MUSIC_SKILLS,
  PROMPT_KEYS,
  PROMPT_TEXT,
  isPromptKey,
  type Level,
  type MusicSkill,
  type PromptKey,
} from "@/lib/profile/about-constants";
import { suggestCourses } from "@/lib/profile/courses";

const IDLE: AboutState = { status: "idle" };

const CHIP =
  "h-10 rounded-full px-3.5 text-sm font-bold transition-colors disabled:opacity-50";

/**
 * "About you": course, level, up to four things you do in music, and one prompt with a short
 * answer. All of it is optional, and all of it shows on the member's match card.
 *
 * The course box suggests from a list as somebody types and accepts anything: the list only
 * saves typing, and a course that is missing from it is just typed. Level is one choice that
 * a second tap clears; skills are up to four toggles, the rest going dim at four. The answer
 * is disabled until a prompt is chosen, and the counter says how much is left.
 *
 * Every value is held in state, so a refusal keeps what was typed. `variant` is "onboarding"
 * for the optional step after taste, where Skip leads on to the photo step; the hidden word
 * it sends is only compared by the action.
 */
export function AboutForm({
  initialCourse,
  initialLevel,
  initialSkills,
  initialPromptKey,
  initialPromptAnswer,
  variant = "page",
}: {
  initialCourse: string | null;
  initialLevel: string | null;
  initialSkills: readonly string[];
  initialPromptKey: string | null;
  initialPromptAnswer: string | null;
  variant?: "page" | "onboarding";
}) {
  const [state, formAction, pending] = useActionState(saveAbout, IDLE);

  const [course, setCourse] = useState(initialCourse ?? "");
  const [level, setLevel] = useState<Level | "">(
    (LEVELS as readonly string[]).includes(initialLevel ?? "")
      ? (initialLevel as Level)
      : "",
  );
  const [skills, setSkills] = useState<MusicSkill[]>(
    initialSkills.filter((skill): skill is MusicSkill =>
      (MUSIC_SKILLS as readonly string[]).includes(skill),
    ),
  );
  const [promptKey, setPromptKey] = useState<PromptKey | "">(
    isPromptKey(initialPromptKey) ? initialPromptKey : "",
  );
  const [answer, setAnswer] = useState(initialPromptAnswer ?? "");
  const [showSuggestions, setShowSuggestions] = useState(false);

  const suggestions = showSuggestions
    ? suggestCourses(course).filter((name) => name !== course)
    : [];

  function toggleSkill(skill: MusicSkill) {
    setSkills((current) =>
      current.includes(skill)
        ? current.filter((item) => item !== skill)
        : current.length >= MAX_MUSIC_SKILLS
          ? current
          : [...current, skill],
    );
  }

  return (
    <form action={formAction} className="mt-4">
      {variant === "onboarding" ? (
        <input
          type="hidden"
          name={ABOUT_FIELDS.next}
          value={ABOUT_NEXT_ONBOARDING}
        />
      ) : null}

      <p className="text-[13px] leading-[1.45] text-muted">
        All optional. What you add here shows on your match card, so people have
        something to talk about.
      </p>

      {/* ---- course ---- */}
      <label htmlFor="about-course" className="mt-5 block text-[15px] font-bold">
        Course
      </label>
      <Input
        id="about-course"
        name={ABOUT_FIELDS.course}
        value={course}
        maxLength={MAX_COURSE}
        autoComplete="off"
        onChange={(event) => {
          setCourse(event.target.value);
          setShowSuggestions(true);
        }}
        onFocus={() => setShowSuggestions(true)}
        className="mt-2"
        aria-describedby="about-course-hint"
      />
      <p id="about-course-hint" className="mt-1.5 text-xs text-muted">
        Pick from the list as you type, or write your own.
      </p>

      {suggestions.length > 0 ? (
        <ul
          aria-label="Course suggestions"
          className="mt-1 overflow-hidden rounded-input border border-border bg-surface-1"
        >
          {suggestions.map((name) => (
            <li key={name}>
              <button
                type="button"
                onClick={() => {
                  setCourse(name);
                  setShowSuggestions(false);
                }}
                className="flex min-h-11 w-full items-center px-4 text-left text-[14px] font-bold text-text"
              >
                {name}
              </button>
            </li>
          ))}
        </ul>
      ) : null}

      {/* ---- level ---- */}
      <p className="mt-6 text-[15px] font-bold" id="about-level">
        Level
      </p>
      <div
        role="radiogroup"
        aria-labelledby="about-level"
        className="mt-2 flex flex-wrap gap-2"
      >
        {LEVELS.map((item) => (
          <button
            key={item}
            type="button"
            role="radio"
            aria-checked={level === item}
            onClick={() => setLevel(level === item ? "" : item)}
            className={`${CHIP} ${
              level === item
                ? "bg-accent-fill text-on-accent"
                : "bg-surface-2 text-text"
            }`}
          >
            {item}
          </button>
        ))}
      </div>
      <input type="hidden" name={ABOUT_FIELDS.level} value={level} />

      {/* ---- skills ---- */}
      <p className="mt-6 text-[15px] font-bold" id="about-skills">
        In music, I…
      </p>
      <div
        role="group"
        aria-labelledby="about-skills"
        className="mt-2 flex flex-wrap gap-2"
      >
        {MUSIC_SKILLS.map((skill) => {
          const on = skills.includes(skill);
          const full = !on && skills.length >= MAX_MUSIC_SKILLS;

          return (
            <button
              key={skill}
              type="button"
              aria-pressed={on}
              disabled={full}
              onClick={() => toggleSkill(skill)}
              className={`${CHIP} ${
                on ? "bg-accent-fill text-on-accent" : "bg-surface-2 text-text"
              }`}
            >
              {skill}
            </button>
          );
        })}
      </div>
      <p className="mt-1.5 text-xs text-muted">
        Up to {MAX_MUSIC_SKILLS}. {skills.length} of {MAX_MUSIC_SKILLS} picked.
      </p>
      {skills.map((skill) => (
        <input key={skill} type="hidden" name={ABOUT_FIELDS.skill} value={skill} />
      ))}

      {/* ---- prompt ---- */}
      <label htmlFor="about-prompt" className="mt-6 block text-[15px] font-bold">
        Your prompt
      </label>
      <select
        id="about-prompt"
        name={ABOUT_FIELDS.promptKey}
        value={promptKey}
        onChange={(event) =>
          setPromptKey(isPromptKey(event.target.value) ? event.target.value : "")
        }
        className="mt-2 h-[var(--h-input)] w-full rounded-input border-2 border-border bg-surface-1 px-4 text-base text-text outline-none focus-visible:border-accent-text"
      >
        <option value="">No prompt</option>
        {PROMPT_KEYS.map((key) => (
          <option key={key} value={key}>
            {PROMPT_TEXT[key]}
          </option>
        ))}
      </select>

      <label htmlFor="about-answer" className="mt-4 block text-[15px] font-bold">
        Your answer
      </label>
      <textarea
        id="about-answer"
        name={ABOUT_FIELDS.promptAnswer}
        value={promptKey === "" ? "" : answer}
        onChange={(event) => setAnswer(event.target.value)}
        disabled={promptKey === ""}
        maxLength={MAX_PROMPT_ANSWER}
        rows={3}
        className="mt-2 w-full resize-none rounded-input border-2 border-border bg-surface-1 px-4 py-3 text-base text-text outline-none focus-visible:border-accent-text disabled:opacity-50"
      />
      <div className="mt-1.5 flex justify-between text-xs text-muted">
        <span>Keep it short and true.</span>
        <span aria-live="polite">
          {promptKey === "" ? 0 : answer.length}/{MAX_PROMPT_ANSWER}
        </span>
      </div>

      {state.status === "error" ? (
        <div
          role="alert"
          className="mt-4 rounded-input border border-danger px-3 py-3"
        >
          <p className="text-[13px] leading-[1.45] text-danger">{state.message}</p>
        </div>
      ) : null}

      <button
        type="submit"
        disabled={pending}
        className="mt-6 h-[var(--h-button-lg)] w-full rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent transition-opacity disabled:opacity-50"
      >
        {pending ? "Saving…" : "Save"}
      </button>

      {variant === "onboarding" ? (
        <Link
          href="/profile?step=photo"
          className="mt-2 flex min-h-11 items-center justify-center text-[14px] font-bold text-muted"
        >
          Skip
        </Link>
      ) : null}
    </form>
  );
}
