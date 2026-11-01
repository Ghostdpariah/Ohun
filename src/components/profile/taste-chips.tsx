import { Lock } from "lucide-react";
import { toggleGenre, toggleIntent } from "@/app/(shell)/profile/actions";
import { GENRES, INTENTS, INTENT_LABELS } from "@/lib/profile/constants";

/**
 * Plain forms, no client state: each chip is a submit button carrying its own
 * value, so a toggle works without JavaScript and the server stays the only
 * writer.
 */
function chipClass(selected: boolean): string {
  return [
    "inline-flex h-[var(--h-chip)] items-center gap-2 whitespace-nowrap rounded-chip px-4",
    "text-sm transition-colors",
    selected
      ? "bg-accent-fill font-extrabold text-on-accent"
      : "bg-surface-2 font-bold text-text hover:bg-surface-3",
  ].join(" ");
}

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

      <h2 className="mt-6 text-lg font-extrabold">I’m here for</h2>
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
                {intent === "open_to_more" ? (
                  <Lock aria-hidden="true" size={16} strokeWidth={2.5} />
                ) : null}
                {INTENT_LABELS[intent]}
              </button>
            </form>
          );
        })}
      </div>

      <p className="mt-2.5 text-[13px] leading-[1.4] text-muted">
        “Open to something more” stays hidden unless the other person picks it
        too.
      </p>
    </>
  );
}
