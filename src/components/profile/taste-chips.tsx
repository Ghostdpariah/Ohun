import { Lock } from "lucide-react";
import { toggleGenre, toggleIntent } from "@/app/(shell)/profile/actions";
import { chipClass } from "@/lib/profile/chip";
import {
  GENRES,
  INTENTS,
  INTENT_LABELS,
  MAX_INTENTS,
  MUTUAL_ONLY_INTENT,
} from "@/lib/profile/constants";

/**
 * Plain forms, no client state: each chip is a submit button carrying its own
 * value, so a toggle works without JavaScript and the server stays the only
 * writer.
 *
 * This is the EDITOR, shown once somebody already has intents. The first
 * choice is made in IntentStep, which holds a selection locally and writes
 * once — per-tap writes there would fill the column on the first tap and the
 * step would vanish mid-choice.
 */

export function TasteChips({
  genres,
  intents,
}: {
  genres: string[];
  intents: string[];
}) {
  return (
    <>
      <h2 className="mt-6 text-lg font-extrabold">Genres you love</h2>
      <div className="mt-3 flex flex-wrap gap-2">
        {GENRES.map((genre) => {
          const selected = genres.includes(genre);
          return (
            <form key={genre} action={toggleGenre} className="contents">
              <button
                type="submit"
                name="genre"
                value={genre}
                aria-pressed={selected}
                className={chipClass(selected)}
              >
                {genre}
              </button>
            </form>
          );
        })}
      </div>

      {/*
        The count is shown because the ceiling is otherwise invisible until you
        hit it: there are five chips and profiles_intents_max allows four, so
        the fifth tap has to be refused. Saying "3 of 4" beforehand is the
        difference between a rule and a dead button.
      */}
      <div className="mt-6 flex items-baseline justify-between">
        <h2 className="text-lg font-extrabold">I’m here for</h2>
        <span className="text-[13px] text-muted">
          {intents.length} of {MAX_INTENTS}
        </span>
      </div>

      <div className="mt-3 flex flex-wrap gap-2">
        {INTENTS.map((intent) => {
          const selected = intents.includes(intent);
          return (
            <form key={intent} action={toggleIntent} className="contents">
              <button
                type="submit"
                name="intent"
                value={intent}
                aria-pressed={selected}
                className={chipClass(selected)}
              >
                {/*
                  The padlock marks the one intent that is not shown to anybody
                  who did not pick it too. Which intent that is lives in
                  MUTUAL_ONLY_INTENT, so this chip and the matching code in M4
                  cannot drift apart about it.
                */}
                {intent === MUTUAL_ONLY_INTENT ? (
                  <Lock aria-hidden="true" size={16} strokeWidth={2.5} />
                ) : null}
                {INTENT_LABELS[intent]}
              </button>
            </form>
          );
        })}
      </div>

      <p className="mt-2.5 text-[13px] leading-[1.4] text-muted">
        Pick up to {MAX_INTENTS}. “{INTENT_LABELS[MUTUAL_ONLY_INTENT]}” stays
        hidden unless the other person picks it too; the rest are shown on your
        profile.
      </p>
    </>
  );
}
