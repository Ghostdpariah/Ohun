import {
  PROMPT_TEXT,
  isMusicSkill,
  isPromptKey,
  type MusicSkill,
} from "@/lib/profile/about-constants";

/**
 * A first line for a mutual match, built on the device from a handful of templates. No AI
 * and nothing stored: it is a string made from what the card already holds, offered with a
 * Copy button and a "not sure what to say?" so nobody has to open with "hi".
 *
 * It uses, in this order of preference, a shared artist together with one of the other
 * person's skills, a shared artist, one skill, or their prompt, and falls back to a plain
 * hello. "Just listen" is not a thing somebody does at you, so it never makes a line.
 *
 * Every piece is plain text from the card. The first name is cut at the first space, the
 * artist is whatever the card named, and the answer is quoted back as written, so a line can
 * never contain more than the other person chose to show.
 */

const SKILL_PHRASE: Record<Exclude<MusicSkill, "Just listen">, string> = {
  Sing: "sing",
  Rap: "rap",
  Produce: "produce",
  DJ: "DJ",
  Guitar: "play guitar",
  Keys: "play keys",
  Drums: "play drums",
  "Write songs": "write songs",
};

export type OpenerInput = {
  displayName: string;
  skills: readonly string[];
  promptKey: string | null;
  promptAnswer: string | null;
  /** The name of an artist both people follow, if one is known. */
  sharedArtist: string | null;
};

function firstWord(name: string): string {
  return name.trim().split(/\s+/)[0] || name;
}

export function buildOpener(input: OpenerInput): string {
  const first = firstWord(input.displayName);

  const skill = input.skills
    .filter(isMusicSkill)
    .filter((item): item is Exclude<MusicSkill, "Just listen"> => item !== "Just listen")[0];

  const artist = input.sharedArtist?.trim() || null;

  if (artist && skill) {
    return `Hey ${first}, saw you ${SKILL_PHRASE[skill]}. Have you heard ${artist}’s new single?`;
  }

  if (artist) {
    return `Hey ${first}, we both follow ${artist}. What is your favourite song of theirs?`;
  }

  if (skill) {
    return `Hey ${first}, saw you ${SKILL_PHRASE[skill]}. What are you working on at the moment?`;
  }

  if (isPromptKey(input.promptKey) && input.promptAnswer) {
    return `Hey ${first}, I read your answer to “${PROMPT_TEXT[input.promptKey].replace(/…$/, "")}”. Tell me more?`;
  }

  return `Hey ${first}, we matched on Ohun. What have you been playing lately?`;
}
