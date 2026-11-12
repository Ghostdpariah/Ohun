"use client";

import { useActionState, useState } from "react";
import { Lock } from "lucide-react";
import { saveTaste, type FormState } from "@/app/(shell)/profile/actions";
import { PinnedSongs } from "@/components/profile/pinned-songs";
import { Button } from "@/components/ui/button";
import { chipClass } from "@/lib/profile/chip";
import {
  GENRES,
  INTENTS,
  INTENT_LABELS,
  MAX_INTENTS,
  MAX_PINNED_SONGS,
  MUTUAL_ONLY_INTENT,
  type Genre,
  type Intent,
} from "@/lib/profile/constants";

const INITIAL: FormState = { status: "idle" };

type PinnedSongView = {
  id: string;
  position: number;
  title: string;
  artist: string;
};

/**
 * The second of the four states /profile can be in: a name, but no intents.
 *
 * Three sections, and only the first is required. The gate in src/proxy.ts
 * tests intents and nothing else, so genres and songs are labelled optional
 * and the Continue button ignores them.
 *
 * ---- what is held locally, and what writes as you go ---------------------
 *
 * Intents and genres are held in component state and written together by one
 * submit. Intents HAVE to be: they are what the gate reads, so a per-tap write
 * would make the array non-empty on the first tap, /profile would re-render
 * into its fourth state, and this screen would vanish halfway through
 * choosing. Genres ride along because they are a column on the same row, so
 * one UPDATE covers both.
 *
 * Pinned songs do NOT. They are rows in another table with their own tested
 * add/replace/remove path, including the iTunes search, and nothing about them
 * touches the gate — adding a song cannot make this screen disappear. So
 * PinnedSongs is reused exactly as the profile uses it and writes per song.
 *
 * That means "one submit" covers the two profile columns, not all three
 * things. Rebuilding the song picker to defer its writes would duplicate the
 * search integration and invent a partial-insert failure mode, to make a
 * sentence true.
 */
export function TasteStep({
  initialGenres,
  songs,
}: {
  /**
   * Whatever they already had. Usually none — but 0021 emptied intents for
   * anybody whose only pick was open_to_more, and it left their genres alone,
   * so those people arrive here with genres already set and must not have them
   * silently cleared by a form that started blank.
   */
  initialGenres: string[];
  songs: PinnedSongView[];
}) {
  const [state, formAction, pending] = useActionState(saveTaste, INITIAL);

  // Intents are empty whenever this renders — that is the condition for
  // rendering it — so there is nothing to seed.
  const [picked, setPicked] = useState<Intent[]>([]);
  const [genres, setGenres] = useState<Genre[]>(() =>
    GENRES.filter((genre) => initialGenres.includes(genre)),
  );

  const atMaxIntents = picked.length >= MAX_INTENTS;

  function toggleIntent(intent: Intent) {
    setPicked((current) =>
      current.includes(intent)
        ? current.filter((item) => item !== intent)
        : current.length >= MAX_INTENTS
          ? current
          : [...current, intent],
    );
  }

  // No ceiling. profiles_genres_max allows 7 and GENRES has 7, so there is
  // nothing to enforce here and nothing to count against.
  function toggleGenre(genre: Genre) {
    setGenres((current) =>
      current.includes(genre)
        ? current.filter((item) => item !== genre)
        : [...current, genre],
    );
  }

  return (
    <section className="mt-2">
      <div className="rounded-[20px] bg-surface-1 p-4">
        <h2 className="text-lg font-extrabold">What are you here for?</h2>

        <div className="mt-3 flex items-baseline justify-between">
          <p className="text-[13px] text-muted">Pick what fits.</p>
          <span className="text-[13px] text-muted">
            {picked.length} of {MAX_INTENTS}
          </span>
        </div>

        <div className="mt-2.5 flex flex-wrap gap-2">
          {INTENTS.map((intent) => {
            const selected = picked.includes(intent);
            const blocked = !selected && atMaxIntents;

            return (
              <button
                key={intent}
                type="button"
                onClick={() => toggleIntent(intent)}
                aria-pressed={selected}
                disabled={blocked}
                className={chipClass(selected, blocked)}
              >
                {intent === MUTUAL_ONLY_INTENT ? (
                  <Lock aria-hidden="true" size={16} strokeWidth={2.5} />
                ) : null}
                {INTENT_LABELS[intent]}
              </button>
            );
          })}
        </div>

        <p className="mt-3 text-[13px] leading-[1.45] text-muted">
          “{INTENT_LABELS[MUTUAL_ONLY_INTENT]}” stays hidden unless the other
          person picks it too. The rest are shown on your profile.
        </p>
      </div>

      <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
        <h2 className="text-lg font-extrabold">
          Genres <OptionalTag />
        </h2>

        {/*
          No count and no number in the copy. profiles_genres_max allows 7 and
          there are 7 genres, so there is no ceiling to report — and a limit
          this screen invented would stop applying the moment somebody opened
          the editor on their own profile.
        */}
        <p className="mt-1 text-[13px] text-muted">
          Pick the ones you actually listen to.
        </p>

        <div className="mt-3 flex flex-wrap gap-2">
          {GENRES.map((genre) => {
            const selected = genres.includes(genre);

            return (
              <button
                key={genre}
                type="button"
                onClick={() => toggleGenre(genre)}
                aria-pressed={selected}
                className={chipClass(selected)}
              >
                {genre}
              </button>
            );
          })}
        </div>
      </div>

      <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
        <div className="flex items-baseline justify-between">
          <h2 className="text-lg font-extrabold">
            Your songs <OptionalTag />
          </h2>
          <span className="text-[13px] text-muted">
            {songs.length} of {MAX_PINNED_SONGS}
          </span>
        </div>
        <p className="mt-1 text-[13px] text-muted">
          The songs that say the most about you.
        </p>

        {/*
          Reused as-is, and it writes each song as you add it rather than
          waiting for Continue. Safe here precisely because the gate reads
          intents only: a saved song cannot make this screen disappear.
        */}
        <PinnedSongs songs={songs} />
      </div>

      <form action={formAction} className="mt-4">
        {picked.map((intent) => (
          <input key={intent} type="hidden" name="intent" value={intent} />
        ))}
        {genres.map((genre) => (
          <input key={genre} type="hidden" name="genre" value={genre} />
        ))}

        {state.status === "error" ? (
          <p role="alert" className="mb-3 text-[13px] leading-[1.4] text-danger">
            {state.message}
          </p>
        ) : null}

        <Button
          type="submit"
          size="lg"
          className="w-full"
          disabled={pending || picked.length === 0}
        >
          {pending ? "Saving…" : "Continue"}
        </Button>
      </form>

      <p className="mt-2.5 text-center text-[13px] text-muted">
        You can change all of this any time.
      </p>
    </section>
  );
}

function OptionalTag() {
  return (
    <span className="ml-1.5 align-middle text-[13px] font-bold text-muted">
      optional
    </span>
  );
}
