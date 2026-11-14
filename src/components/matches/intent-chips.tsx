import { Lock } from "lucide-react";
import {
  INTENT_LABELS,
  MUTUAL_ONLY_INTENT,
  isIntent,
} from "@/lib/profile/constants";

/**
 * The "here for" chips on a match card.
 *
 * The list arrives already filtered: my_matches() strips meet_someone unless
 * the viewer chose it too (0021's rule), so whatever is in it is safe to show.
 * This only labels it, and gives the one intent that carries the rule its
 * padlock, as the profile chips do.
 *
 * A value this build does not know is dropped rather than printed: a chip
 * should never show a raw database string.
 */
export function IntentChips({ intents }: { intents: readonly string[] }) {
  const known = intents.filter(isIntent);

  if (known.length === 0) return null;

  return (
    <ul className="flex flex-wrap gap-1.5">
      {known.map((intent) => (
        <li
          key={intent}
          className="inline-flex items-center gap-1.5 rounded-full bg-surface-2 px-2.5 py-1 text-xs font-bold text-text"
        >
          {intent === MUTUAL_ONLY_INTENT ? (
            <Lock aria-hidden="true" size={12} strokeWidth={2.6} />
          ) : null}
          {INTENT_LABELS[intent]}
        </li>
      ))}
    </ul>
  );
}

/** True when the card is showing the padlocked intent. */
export function showsMutualOnlyIntent(intents: readonly string[]): boolean {
  return intents.includes(MUTUAL_ONLY_INTENT);
}
