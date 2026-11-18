import { PROMPT_TEXT, isMusicSkill, isPromptKey } from "@/lib/profile/about-constants";

/**
 * The small pieces of somebody's About-you fields on a match card and its expanded form.
 * Server-safe and hook-free, so a client card and a server page can both draw them.
 *
 * Every value is a text child (never markup), and a value this build does not know is dropped
 * rather than printed: a chip never shows a raw database string. The fields are all optional,
 * so each piece draws nothing when it has nothing.
 */

/** "Computer Science · 300L", or just one of them, or nothing. */
export function CourseLevelLine({
  course,
  level,
  className = "",
}: {
  course: string | null;
  level: string | null;
  className?: string;
}) {
  const parts = [course, level].filter((part): part is string => Boolean(part));

  if (parts.length === 0) return null;

  return (
    <p className={`text-[13px] leading-[1.35] text-muted ${className}`}>
      {parts.join(" · ")}
    </p>
  );
}

export function SkillChips({
  skills,
  className = "",
}: {
  skills: readonly string[];
  className?: string;
}) {
  const known = skills.filter(isMusicSkill);

  if (known.length === 0) return null;

  return (
    <ul className={`flex flex-wrap gap-1.5 ${className}`}>
      {known.map((skill) => (
        <li
          key={skill}
          className="inline-flex rounded-full bg-surface-3 px-2.5 py-1 text-xs font-bold text-text"
        >
          {skill}
        </li>
      ))}
    </ul>
  );
}

/** The prompt and the answer, on the expanded card. */
export function PromptBlock({
  promptKey,
  answer,
  className = "",
}: {
  promptKey: string | null;
  answer: string | null;
  className?: string;
}) {
  if (!isPromptKey(promptKey) || !answer) return null;

  return (
    <div className={`rounded-[20px] bg-surface-1 p-4 ${className}`}>
      <h2 className="text-[13px] font-extrabold text-muted">
        {PROMPT_TEXT[promptKey]}
      </h2>
      <p className="mt-1.5 text-[15px] font-bold leading-[1.45]">
        &ldquo;{answer}&rdquo;
      </p>
    </div>
  );
}
