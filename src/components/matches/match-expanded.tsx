"use client";

import { useState, type ReactNode } from "react";
import { ChevronLeft } from "lucide-react";
import {
  CourseLevelLine,
  PromptBlock,
  SkillChips,
} from "@/components/matches/about-bits";
import { DecisionButtons } from "@/components/matches/decision-buttons";
import {
  IntentChips,
  showsMutualOnlyIntent,
} from "@/components/matches/intent-chips";
import { OauBadge } from "@/components/verify/oau-badge";
import { firstName } from "@/lib/blocks/names";
import { isMusicSkill } from "@/lib/profile/about-constants";
import type { MatchCardData, MatchDetail } from "@/lib/matches/types";

type Props = {
  card: MatchCardData;
  detail: MatchDetail | null;
  /** The music band, placed where the design puts it: under the header. */
  band: ReactNode;
  onBack: () => void;
  onDecide: (decision: "pass" | "hi") => void;
  onPhotoError: (index: number) => void;
  /** Opens the options sheet for this card: Report, Block, Cancel. */
  onOptions: () => void;
};

/**
 * A card opened up: every photo the member can see, what they are here for,
 * and what the two of them share.
 *
 * It draws from the SAME match_detail result the card already holds. Opening it
 * makes no second call for the data; the parent only signs the remaining photo
 * URLs, which is the one thing still missing (ruling A2).
 *
 * One thing the design draws is deliberately not here: a count of hidden or
 * Matches-only photos. "Some photos only unlock if you you match" is the whole
 * of what it says, constant for every card.
 *
 * "Report or block" opens the options sheet, which is Report, Block and Cancel
 * (it was "Block" alone, straight to the confirmation, until reports existed:
 * a sheet of one row would have been a tap to reach a tap).
 */
export function MatchExpanded({
  card,
  detail,
  band,
  onBack,
  onDecide,
  onPhotoError,
  onOptions,
}: Props) {
  const [shown, setShown] = useState(0);

  const count = detail?.photoCount ?? 0;
  const url = detail?.photoUrls[shown] ?? null;
  const sharesAnything =
    detail !== null &&
    (detail.sharedArtists.length > 0 ||
      detail.sharedSongs.length > 0 ||
      detail.sharedGenres.length > 0);

  return (
    <div className="pb-[140px]">
      <div className="flex h-16 items-center gap-2 pt-3">
        <button
          type="button"
          onClick={onBack}
          aria-label="Back to matches"
          className="-ml-2.5 flex size-11 items-center justify-center rounded-full text-text"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2.2} />
        </button>
        <h1 className="min-w-0 truncate text-xl font-extrabold">
          {card.displayName}
        </h1>
      </div>

      {band}

      <div className="mt-3.5 aspect-[350/380] w-full overflow-hidden rounded-3xl bg-surface-2">
        {url ? (
          // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
          <img
            decoding="async"
            src={url}
            alt={`Photo ${shown + 1} of ${count} of ${card.displayName}`}
            onError={() => onPhotoError(shown)}
            className="size-full object-cover"
          />
        ) : (
          <div
            aria-hidden="true"
            className="flex size-full items-center justify-center bg-accent-fill text-7xl font-extrabold text-on-accent"
          >
            {card.displayName.slice(0, 1).toUpperCase()}
          </div>
        )}
      </div>

      {count > 1 ? (
        <ul
          aria-label="More photos"
          className="mt-2.5 grid grid-cols-4 justify-between gap-2"
        >
          {Array.from({ length: Math.min(count, 6) }, (_, index) => {
            const thumb = detail?.photoUrls[index] ?? null;

            return (
              <li key={index}>
                <button
                  type="button"
                  onClick={() => setShown(index)}
                  aria-label={`Show photo ${index + 1} of ${count}`}
                  aria-pressed={index === shown}
                  className={[
                    "block aspect-[80/96] w-full overflow-hidden rounded-xl bg-surface-2",
                    index === shown ? "ring-2 ring-accent-text" : "",
                  ].join(" ")}
                >
                  {thumb ? (
                    // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
                    <img
                      loading="lazy"
                      decoding="async"
                      src={thumb}
                      alt=""
                      onError={() => onPhotoError(index)}
                      className="size-full object-cover"
                    />
                  ) : null}
                </button>
              </li>
            );
          })}
        </ul>
      ) : null}

      <p className="mt-2.5 text-xs leading-[1.4] text-muted">
        Some photos only unlock if you match.
      </p>

      {/* 0037: the badge, the course and level, what they do in music, and their prompt. */}
      {card.verified || card.course || card.level ? (
        <div className="mt-4">
          {card.verified ? <OauBadge /> : null}
          <CourseLevelLine
            course={card.course}
            level={card.level}
            className={card.verified ? "mt-1.5" : ""}
          />
        </div>
      ) : null}

      {card.musicSkills.some(isMusicSkill) ? (
        <>
          <h2 className="mt-[22px] text-[13px] font-extrabold uppercase tracking-[0.4px] text-muted">
            In music
          </h2>
          <SkillChips skills={card.musicSkills} className="mt-2.5" />
        </>
      ) : null}

      <PromptBlock
        promptKey={card.promptKey}
        answer={card.promptAnswer}
        className="mt-[22px]"
      />

      {card.intents.length > 0 ? (
        <>
          <h2 className="mt-[22px] text-[13px] font-extrabold uppercase tracking-[0.4px] text-muted">
            Here for
          </h2>
          <div className="mt-2.5">
            <IntentChips intents={card.intents} />
          </div>
          {showsMutualOnlyIntent(card.intents) ? (
            <p className="mt-2 text-xs leading-[1.4] text-muted">
              Meet someone shows only because you picked it too.
            </p>
          ) : null}
        </>
      ) : null}

      {sharesAnything && detail ? (
        <div className="mt-[22px] rounded-[20px] bg-surface-1 p-4">
          <h2 className="text-lg font-extrabold">What you share</h2>

          {detail.sharedArtists.length > 0 ? (
            <>
              <h3 className="mt-3.5 text-[13px] font-extrabold text-muted">
                Artists you both follow
              </h3>
              <ul className="mt-1">
                {detail.sharedArtists.map((artist) => (
                  <li
                    key={artist.artistId}
                    className="flex h-14 items-center gap-3"
                  >
                    <ArtistAvatar name={artist.name} url={artist.photoUrl} />
                    {/* A name, as a text child. There is no genre line: an
                        artist has no genre, so the design does not draw one. */}
                    <span className="min-w-0 truncate text-[15px] font-bold">
                      {artist.name}
                    </span>
                  </li>
                ))}
              </ul>
            </>
          ) : null}

          {detail.sharedSongs.length > 0 ? (
            <>
              <h3 className="mt-3 text-[13px] font-extrabold text-muted">
                {detail.sharedSongs.length === 1
                  ? "A song you both pinned"
                  : "Songs you both pinned"}
              </h3>
              <ul className="mt-1">
                {detail.sharedSongs.map((song) => (
                  <li
                    key={`${song.sourceId ?? "manual"}:${song.title}:${song.artistName}`}
                    className="flex h-14 items-center gap-3"
                  >
                    <div
                      aria-hidden="true"
                      className="size-10 shrink-0 rounded-lg bg-surface-3"
                    />
                    <div className="min-w-0">
                      <div className="truncate text-[15px] font-bold">
                        {song.title}
                      </div>
                      <div className="truncate text-[13px] text-muted">
                        {song.artistName}
                      </div>
                    </div>
                  </li>
                ))}
              </ul>
            </>
          ) : null}

          {detail.sharedGenres.length > 0 ? (
            <>
              <h3 className="mt-3 text-[13px] font-extrabold text-muted">
                Genres
              </h3>
              <ul className="mt-2 flex flex-wrap gap-1.5">
                {detail.sharedGenres.map((genre) => (
                  <li
                    key={genre}
                    className="inline-flex rounded-full bg-surface-2 px-2.5 py-1 text-xs font-bold"
                  >
                    {genre}
                  </li>
                ))}
              </ul>
            </>
          ) : null}
        </div>
      ) : null}

      <button
        type="button"
        onClick={onOptions}
        aria-haspopup="dialog"
        className="mx-auto mt-4 flex h-11 items-center px-3 text-sm font-bold text-muted underline"
      >
        Report or block {firstName(card.displayName)}
      </button>

      <div className="sticky bottom-0 -mx-5 mt-6 border-t border-border bg-bg px-5 pb-5 pt-3.5">
        <DecisionButtons name={card.displayName} onDecide={onDecide} />
      </div>
    </div>
  );
}

function ArtistAvatar({ name, url }: { name: string; url: string | null }) {
  return url ? (
    // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
    <img
      loading="lazy"
      decoding="async"
      src={url}
      alt=""
      className="size-10 shrink-0 rounded-full bg-surface-2 object-cover"
    />
  ) : (
    <div
      aria-hidden="true"
      className="flex size-10 shrink-0 items-center justify-center rounded-full bg-surface-3 text-sm font-extrabold"
    >
      {name.slice(0, 1).toUpperCase()}
    </div>
  );
}
