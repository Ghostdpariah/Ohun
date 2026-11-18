"use client";

import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { AmbientBand } from "@/components/matches/ambient-band";
import { DecisionButtons } from "@/components/matches/decision-buttons";
import { EmptyState } from "@/components/matches/empty-state";
import { MatchCard } from "@/components/matches/match-card";
import { MatchExpanded } from "@/components/matches/match-expanded";
import {
  MatchesHeader,
  NoHandlesBanner,
} from "@/components/matches/matches-header";
import { MutualPanel } from "@/components/matches/mutual-panel";
import { usePlayer } from "@/components/player/player-provider";
import { BlockConfirmSheet } from "@/components/safety/block-confirm-sheet";
import { OptionsSheet } from "@/components/safety/options-sheet";
import { ReportSheet } from "@/components/safety/report-sheet";
import { firstName } from "@/lib/blocks/names";
import type { PlayerTrack } from "@/components/player/queue";
import {
  fetchAmbientQueue,
  getCardDetail,
  getCardPhotos,
  getMyAvatarUrl,
} from "@/app/(shell)/matches/actions";
import { VerifyNudge } from "@/components/verify/verify-nudge";
import { decideMatch } from "@/lib/matches/decide";
import { buildOpener } from "@/lib/matches/opener";
import type { MatchCardData, MatchDetail } from "@/lib/matches/types";

/** Decisions inside this window of the last one are ignored: a double tap. */
const DECIDE_LOCK_MS = 300;

type DetailState = MatchDetail | "gone" | "error";

type MutualState = {
  displayName: string;
  reason: string | null;
  theirPhotoUrl: string | null;
  myPhotoUrl: string | null;
  whatsapp: string | null;
  instagram: string | null;
  /** A suggested first line, built here from the card; never stored. */
  opener: string | null;
};

type Props = {
  cards: MatchCardData[];
  /** match_detail for the first two cards, fetched on the server. */
  initialDetails: Record<string, MatchDetail>;
  initialConnectionCount: number;
  /** Whether the viewer has set any handle of their own. */
  hasHandles: boolean;
  /** The first queue for the music band; may be empty. */
  ambientTracks: PlayerTrack[];
  /** A one-line notice under the header, such as "Handles saved". */
  notice?: ReactNode;
  /** True when the member is known NOT to be OAU verified (0037): draws the nudge banner. */
  showVerifyNudge?: boolean;
};

/**
 * The matches screen: the stack, the expanded card, the mutual moment, the
 * empty state, and the music band over all of them.
 *
 * ---- what it fetches, and when (ruling A2) ---------------------------------
 *
 * match_detail is requested when a card becomes the TOP card, and the NEXT
 * card's is prefetched. Nothing further ahead: with 50 cards in the cache,
 * fetching them all would pay for 48 that may never be seen. The first two
 * arrive with the page. Photo 1 comes with the detail; every later photo is
 * fetched when somebody taps to it, and signed only then. A URL that fails to
 * load is almost always an expired one, so it is asked for again once.
 *
 * ---- decisions --------------------------------------------------------------
 *
 * Optimistic: the next card is on screen before decide_match() has answered,
 * because the answer only matters for a hi. A pass is not waited on at all.
 * "Gone" (P0047 or P0048) is not an error and says nothing; the stack has
 * already moved on.
 *
 * ---- the band ---------------------------------------------------------------
 *
 * It takes the player over only when nothing is playing (the provider decides),
 * and gives it back, with the feed queue restored paused, when this screen
 * unmounts.
 */
export function MatchesScreen({
  cards,
  initialDetails,
  initialConnectionCount,
  hasHandles,
  ambientTracks,
  notice = null,
  showVerifyNudge = false,
}: Props) {
  const { ambient } = usePlayer();

  // Stable callbacks, destructured so the effect below does not re-run every
  // time the band's state changes: that would hand the player back and take it
  // again on every play and pause.
  const { enter: enterAmbient, exit: exitAmbient } = ambient;
  const resumeIfBlocked = ambient.resumeIfBlocked;

  /**
   * The cards still to decide, the top one first. A list that shrinks, not an
   * index into a fixed one, because a hi that fails to send puts its card back
   * on top, and "back on top" has to mean something even after the member has
   * moved on to later cards.
   */
  const [remaining, setRemaining] = useState<MatchCardData[]>(cards);
  const [hiFailed, setHiFailed] = useState(false);
  const [photoIndex, setPhotoIndex] = useState(0);
  const [view, setView] = useState<"stack" | "expanded">("stack");
  const [mutual, setMutual] = useState<MutualState | null>(null);
  /**
   * The card whose sheet is open, and which one. Options leads to Report or to
   * the block confirmation; a card that is open in none of them has no target.
   */
  const [target, setTarget] = useState<MatchCardData | null>(null);
  const [sheet, setSheet] = useState<"options" | "report" | "block">("options");
  const [connectionCount, setConnectionCount] = useState(initialConnectionCount);
  const [details, setDetails] = useState<Record<string, DetailState>>(
    initialDetails,
  );

  const requested = useRef(new Set<string>(Object.keys(initialDetails)));
  const photoRetries = useRef(new Set<string>());
  const lastDecisionAt = useRef(0);

  const card = remaining[0] ?? null;
  const cardDetail = card ? details[card.offerId] : undefined;
  const detail = typeof cardDetail === "object" ? cardDetail : null;

  // -------------------------------------------------------------------------
  // The band
  // -------------------------------------------------------------------------
  // An empty stack on LOAD means no band and no music: there is nothing to
  // match, and starting sound on a screen with nothing on it would be noise
  // with no reason. This is deliberately a decision about the page as it
  // arrived. A stack that empties DURING the session keeps its band, because
  // the member was already listening and the band is the only place to pause.
  const startAmbient = cards.length > 0;

  useEffect(() => {
    if (!startAmbient) return;

    enterAmbient(ambientTracks, fetchAmbientQueue);

    return () => exitAmbient();
  }, [startAmbient, enterAmbient, exitAmbient, ambientTracks]);

  // -------------------------------------------------------------------------
  // Detail: the top card's and the next card's, and nothing further ahead
  // -------------------------------------------------------------------------
  useEffect(() => {
    for (const upcoming of [remaining[0], remaining[1]]) {
      if (!upcoming || requested.current.has(upcoming.offerId)) continue;

      requested.current.add(upcoming.offerId);

      void getCardDetail(upcoming.offerId).then((result) => {
        setDetails((current) => ({
          ...current,
          [upcoming.offerId]:
            result.status === "ok" ? result.detail : result.status,
        }));
      });
    }
  }, [remaining]);

  // A card that turns out to be gone is skipped without a word.
  useEffect(() => {
    if (card && details[card.offerId] === "gone") {
      setRemaining((current) => current.slice(1));
      setPhotoIndex(0);
    }
  }, [card, details]);

  const mergePhotoUrls = useCallback(
    (offerId: string, urls: Record<number, string | null>) => {
      setDetails((current) => {
        const existing = current[offerId];
        if (!existing || typeof existing === "string") return current;

        const photoUrls = [...existing.photoUrls];
        for (const [key, value] of Object.entries(urls)) {
          photoUrls[Number(key)] = value;
        }

        return { ...current, [offerId]: { ...existing, photoUrls } };
      });
    },
    [],
  );

  const loadPhotos = useCallback(
    (offerId: string, indices: number[]) => {
      void getCardPhotos(offerId, indices).then((result) => {
        if (result.status === "ok") mergePhotoUrls(offerId, result.urls);
      });
    },
    [mergePhotoUrls],
  );

  function showPhoto(next: number) {
    if (!card) return;

    setPhotoIndex(next);

    // Signed only now, because somebody tapped to it.
    if (detail && detail.photoUrls[next] === null) {
      loadPhotos(card.offerId, [next]);
    }
  }

  /**
   * A photo that will not load is, nearly always, a URL that has outlived its
   * 300 seconds. Ask for a new one — once per photo, so a photo that is really
   * broken cannot start a loop.
   */
  function photoFailed(failedIndex: number) {
    if (!card) return;

    const key = `${card.offerId}:${failedIndex}`;
    if (photoRetries.current.has(key)) return;

    photoRetries.current.add(key);
    loadPhotos(card.offerId, [failedIndex]);
  }

  function openExpanded() {
    if (!card || !detail) return;

    setView("expanded");

    // The one thing the expanded card still needs is the remaining photo URLs.
    // Its words are the detail the card already holds.
    const missing = detail.photoUrls
      .map((url, position) => (url === null ? position : -1))
      .filter((position) => position >= 0);

    if (missing.length > 0) loadPhotos(card.offerId, missing);
  }

  // -------------------------------------------------------------------------
  // Deciding
  // -------------------------------------------------------------------------
  function decide(decision: "pass" | "hi") {
    if (!card) return;

    const now = Date.now();
    if (now - lastDecisionAt.current < DECIDE_LOCK_MS) return;
    lastDecisionAt.current = now;

    // Resumes the band ONLY if the browser had refused it, and this tap is the
    // gesture it was waiting for. Never after the member pressed pause.
    resumeIfBlocked();

    const decided = card;
    const decidedDetail =
      typeof details[decided.offerId] === "object"
        ? (details[decided.offerId] as MatchDetail)
        : null;
    const theirPhotoUrl = decidedDetail?.photoUrls[0] ?? null;
    // For the suggested first line on a mutual match: the first artist you both follow.
    const sharedArtist = decidedDetail?.sharedArtists[0]?.name ?? null;

    // Optimistic: the next card is up before the database has answered.
    setHiFailed(false);
    setView("stack");
    setRemaining((current) => current.slice(1));
    setPhotoIndex(0);

    void decideMatch(decided.offerId, decision).then(async (result) => {
      // A hi that did not send is the one failure the member must hear about:
      // they believe they said hi and the other person never will see it. The
      // card goes back on top, and the message sits by the buttons. A failed
      // PASS stays silent: nothing was promised, and the card is back on the
      // next load. "Gone" (P0047 or P0048) is not a failure and says nothing.
      if (result.status === "error") {
        if (decision === "hi") {
          setRemaining((current) => [decided, ...current]);
          setPhotoIndex(0);
          setHiFailed(true);
        }
        return;
      }

      if (result.status !== "ok" || decision !== "hi" || !result.mutual) return;

      setConnectionCount((count) => count + 1);

      const myPhotoUrl = await getMyAvatarUrl().catch(() => null);

      setMutual({
        displayName: decided.displayName,
        reason: decided.reason,
        theirPhotoUrl,
        myPhotoUrl,
        whatsapp: result.whatsapp,
        instagram: result.instagram,
        opener: buildOpener({
          displayName: decided.displayName,
          skills: decided.musicSkills,
          promptKey: decided.promptKey,
          promptAnswer: decided.promptAnswer,
          sharedArtist,
        }),
      });
    });
  }

  // -------------------------------------------------------------------------
  // Blocking
  // -------------------------------------------------------------------------
  /**
   * The block is in place. The card leaves the stack and the member lands on the
   * next one, with no reload: the same move a pass makes, minus the decision. No
   * decision is recorded, and none is needed: the cached offer stays in the
   * table and is filtered on every read (0029), so it cannot come back.
   */
  function closeSheets() {
    setTarget(null);
    setSheet("options");
  }

  function blocked(offerId: string) {
    closeSheets();
    setHiFailed(false);
    setView("stack");
    setRemaining((current) =>
      current.filter((item) => item.offerId !== offerId),
    );
    setPhotoIndex(0);
  }

  // -------------------------------------------------------------------------
  // Render
  // -------------------------------------------------------------------------
  if (mutual) {
    return (
      <div className="px-5 pb-6">
        <MatchesHeader connectionCount={connectionCount} />
        <AmbientBand />
        <MutualPanel
          displayName={mutual.displayName}
          reason={mutual.reason}
          theirPhotoUrl={mutual.theirPhotoUrl}
          myPhotoUrl={mutual.myPhotoUrl}
          whatsapp={mutual.whatsapp}
          instagram={mutual.instagram}
          viewerHasHandles={hasHandles}
          opener={mutual.opener}
          onKeepSwiping={() => setMutual(null)}
        />
      </div>
    );
  }

  if (view === "expanded" && card) {
    return (
      <div className="px-5">
        <MatchExpanded
          card={card}
          detail={detail}
          band={<AmbientBand />}
          onBack={() => setView("stack")}
          onDecide={decide}
          onPhotoError={photoFailed}
          onOptions={() => {
            setSheet("options");
            setTarget(card);
          }}
        />

        {target ? (
          <>
            <OptionsSheet
              open={sheet === "options"}
              title={target.displayName}
              onReport={() => setSheet("report")}
              reportLabel={`Report ${firstName(target.displayName)}`}
              reportHint={`Tell us something’s wrong. ${firstName(target.displayName)} won’t know it was you.`}
              blockLabel={`Block ${firstName(target.displayName)}`}
              blockHint={`You won’t see each other anywhere on Ohun. ${firstName(target.displayName)} isn’t told.`}
              onBlock={() => setSheet("block")}
              onClose={closeSheets}
            />

            <ReportSheet
              open={sheet === "report"}
              kind="person"
              source="offer"
              refId={target.offerId}
              name={target.displayName}
              onClose={closeSheets}
              onFinished={({ alsoBlocked }) => {
                // Blocking in the same call takes the card off the stack, after
                // "Report sent" has been read; a report alone leaves it, and the
                // member can still pass.
                if (alsoBlocked) blocked(target.offerId);
                else closeSheets();
              }}
            />

            <BlockConfirmSheet
              open={sheet === "block"}
              source="offer"
              refId={target.offerId}
              displayName={target.displayName}
              onClose={closeSheets}
              onBlocked={() => blocked(target.offerId)}
            />
          </>
        ) : null}
      </div>
    );
  }

  return (
    <div className="px-5 pb-6">
      <MatchesHeader connectionCount={connectionCount} />

      {notice}

      {showVerifyNudge ? <VerifyNudge className="mb-3" /> : null}

      {hasHandles ? null : <NoHandlesBanner />}

      <AmbientBand />

      {card ? (
        <>
          <div className="relative mt-3.5">
            {/* The edge of the next card, peeking out behind this one. */}
            <div
              aria-hidden="true"
              className="absolute inset-x-3.5 top-3.5 bottom-[-14px] rounded-3xl bg-surface-2"
            />
            <MatchCard
              key={card.offerId}
              card={card}
              detail={detail}
              photoIndex={photoIndex}
              onPhotoIndex={showPhoto}
              onPhotoError={photoFailed}
              onDecide={decide}
              onExpand={openExpanded}
            />
          </div>

          <div className="mt-7">
            <DecisionButtons name={card.displayName} onDecide={decide} />
          </div>

          {hiFailed ? (
            <p
              role="alert"
              className="mt-3 text-center text-[13px] font-bold text-danger"
            >
              {"That didn't go through. Try again."}
            </p>
          ) : null}

          <p className="mt-2.5 text-center text-xs text-muted">
            Swipe right to connect, left to pass. They only find out if
            it&rsquo;s mutual.
          </p>
        </>
      ) : (
        <EmptyState />
      )}
    </div>
  );
}
