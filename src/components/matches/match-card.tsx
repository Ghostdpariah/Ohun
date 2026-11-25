"use client";

import { useEffect, useRef, useState, type PointerEvent } from "react";
import { ChevronDown, Music2 } from "lucide-react";
import { CourseLevelLine, SkillChips } from "@/components/matches/about-bits";
import { IntentChips } from "@/components/matches/intent-chips";
import { OauBadge } from "@/components/verify/oau-badge";
import {
  followStarts,
  pointerKindOf,
  releasedAsDrag,
  travelOf,
  type PointerKind,
} from "@/lib/matches/gesture";
import type { MatchCardData, MatchDetail } from "@/lib/matches/types";

/** How far a card has to travel before letting go counts as a decision. */
const SWIPE_THRESHOLD = 90;

const FLY_MS = 180;

/**
 * A finger that has moved this far in total (px) has shown which way it is going, and
 * the direction is locked for the rest of that touch. Deliberately smaller than the
 * 18 px the card waits for before it follows (TOUCH_FOLLOW_START in gesture.ts): the
 * browser decides what a touch is for before the card does, so the lock has to come
 * first. It is NOT a tap rule and does not touch any of the tap numbers.
 */
const DIRECTION_LOCK_PX = 6;

type Props = {
  card: MatchCardData;
  /** Null until match_detail has answered; the card still shows its words. */
  detail: MatchDetail | null;
  photoIndex: number;
  onPhotoIndex: (index: number) => void;
  /** A signed URL that failed to load, almost always an expired one. */
  onPhotoError: (index: number) => void;
  onDecide: (decision: "pass" | "hi") => void;
  onExpand: () => void;
};

/**
 * The card on top of the stack.
 *
 * Right is hi and left is pass, and letting go past the threshold decides. The
 * ✓ and ✗ buttons under the stack do the same thing, so nothing depends on the
 * gesture.
 *
 * The photo is a carousel: tap the right half for the next, the left half for
 * the previous. Only the photo on show has a URL. The others are fetched when
 * somebody taps to them (ruling A2), which is why a slot can be null without
 * meaning "no photo".
 *
 * Pointer capture is taken only after the pointer has really moved. Capturing
 * on pointerdown would redirect the click that follows to this wrapper and
 * strand the photo buttons and "See more" inside it.
 *
 * TAP OR DRAG. A mouse is a drag as soon as it has moved 6 px sideways, as it
 * always was. A finger is not decided by its first few pixels, because an
 * ordinary tap wobbles by about that much: the card waits until the finger has
 * clearly gone somewhere, and the gesture is called a tap or a drag when the
 * finger LIFTS, from the total movement and how long it took. The rules and the
 * numbers are in src/lib/matches/gesture.ts.
 */
export function MatchCard({
  card,
  detail,
  photoIndex,
  onPhotoIndex,
  onPhotoError,
  onDecide,
  onExpand,
}: Props) {
  const [dx, setDx] = useState(0);
  const [flying, setFlying] = useState<"pass" | "hi" | null>(null);

  const startX = useRef<number | null>(null);
  const startY = useRef(0);
  const startAt = useRef(0);
  /** A mouse, or a finger or pen: they are decided by different rules. */
  const kind = useRef<PointerKind>("mouse");
  /** The furthest the pointer has been from where it landed. */
  const maxTravel = useRef(0);
  const dxRef = useRef(0);
  const captured = useRef(false);
  /** True once a drag has happened, so the click that ends it is ignored. */
  const dragged = useRef(false);

  const count = detail?.photoCount ?? 0;
  const url = detail?.photoUrls[photoIndex] ?? null;

  const articleRef = useRef<HTMLElement>(null);

  /*
    WHY NATIVE TOUCH LISTENERS, on top of the pointer events and touch-action: pan-y.

    iOS Safari does not reliably honour touch-action: pan-y. It looks at the first few
    pixels of a touch and, if it is not sure the page is not going to scroll, claims
    the touch for scrolling and fires pointercancel. The card then sees a "release"
    after a few pixels, treats it as a short drag and snaps back. By the time the card
    would have started to follow (TOUCH_FOLLOW_START, 18 px) iOS has already decided.

    The one thing iOS does respect is preventDefault() on touchmove: it then does not
    scroll the page and does not take the touch away. That has to be done in a listener
    added with { passive: false }, because React attaches onTouchMove as a passive
    listener and calling preventDefault() in a passive one does nothing.

    So: on touchstart remember where the finger landed. On the first touchmove that
    puts it more than DIRECTION_LOCK_PX away, decide the direction once. Horizontal
    means the finger is pulling the card: preventDefault() on every touchmove from
    then on. Vertical means the member is scrolling the page: never preventDefault(),
    so the page scrolls as normal. A second finger down (a pinch) is left to the
    browser. The pointer handlers above are unchanged and still do the following,
    the threshold and the tap rules; this only stops iOS taking the touch away.

    It can only be confirmed on a real iPhone: desktop browsers and simulators do not
    reproduce the claim.
  */
  const touchStart = useRef<{ x: number; y: number } | null>(null);
  const touchDirection = useRef<"horizontal" | "vertical" | null>(null);

  useEffect(() => {
    const element = articleRef.current;

    if (!element) return;

    function onTouchStart(event: TouchEvent) {
      touchDirection.current = null;

      if (event.touches.length !== 1) {
        // More than one finger is not a swipe. Leave it to the browser.
        touchStart.current = null;
        touchDirection.current = "vertical";
        return;
      }

      touchStart.current = {
        x: event.touches[0].clientX,
        y: event.touches[0].clientY,
      };
    }

    function onTouchMove(event: TouchEvent) {
      const start = touchStart.current;

      if (!start || event.touches.length !== 1) return;

      if (touchDirection.current === null) {
        const dx = event.touches[0].clientX - start.x;
        const dy = event.touches[0].clientY - start.y;

        // Not far enough to know yet.
        if (Math.hypot(dx, dy) <= DIRECTION_LOCK_PX) return;

        touchDirection.current =
          Math.abs(dx) > Math.abs(dy) ? "horizontal" : "vertical";
      }

      // cancelable is false once the browser is already scrolling; calling
      // preventDefault() then only logs a warning, so ask first.
      if (touchDirection.current === "horizontal" && event.cancelable) {
        event.preventDefault();
      }
    }

    element.addEventListener("touchstart", onTouchStart, { passive: false });
    element.addEventListener("touchmove", onTouchMove, { passive: false });

    return () => {
      element.removeEventListener("touchstart", onTouchStart);
      element.removeEventListener("touchmove", onTouchMove);
    };
  }, []);

  function handlePointerDown(event: PointerEvent<HTMLDivElement>) {
    if (flying) return;
    startX.current = event.clientX;
    startY.current = event.clientY;
    startAt.current = event.timeStamp;
    kind.current = pointerKindOf(event.pointerType);
    maxTravel.current = 0;
    dxRef.current = 0;
    captured.current = false;
    dragged.current = false;
  }

  function handlePointerMove(event: PointerEvent<HTMLDivElement>) {
    if (startX.current === null || flying) return;

    const delta = event.clientX - startX.current;

    maxTravel.current = Math.max(
      maxTravel.current,
      travelOf(kind.current, delta, event.clientY - startY.current),
    );

    if (!captured.current && followStarts(kind.current, delta)) {
      captured.current = true;
      // A mouse is called a drag here, as it always was. A finger is called a
      // tap or a drag when it lifts, in handlePointerEnd.
      if (kind.current === "mouse") dragged.current = true;
      event.currentTarget.setPointerCapture(event.pointerId);
    }

    if (captured.current) {
      dxRef.current = delta;
      setDx(delta);
    }
  }

  function handlePointerEnd(event: PointerEvent<HTMLDivElement>) {
    if (startX.current === null) return;

    startX.current = null;

    // The finger's verdict. A card that visibly followed it is a drag whatever
    // the numbers say; otherwise the most it travelled and how long it took
    // decide, so a wobbly tap never swallows the click that follows. A cancelled
    // gesture is not a lift and has no click after it.
    if (kind.current !== "mouse" && event.type === "pointerup") {
      dragged.current =
        captured.current ||
        releasedAsDrag(
          kind.current,
          maxTravel.current,
          event.timeStamp - startAt.current,
        );
    }

    if (captured.current) {
      try {
        event.currentTarget.releasePointerCapture(event.pointerId);
      } catch {
        // Already released, which is fine.
      }
    }

    captured.current = false;

    const delta = dxRef.current;
    dxRef.current = 0;

    if (Math.abs(delta) >= SWIPE_THRESHOLD) {
      fling(delta > 0 ? "hi" : "pass");
    } else {
      setDx(0);
    }
  }

  function fling(direction: "pass" | "hi") {
    // No flying card for somebody who has asked for less motion.
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      onDecide(direction);
      return;
    }

    setFlying(direction);
    window.setTimeout(() => onDecide(direction), FLY_MS);
  }

  /** A click that ends a drag is not a tap. */
  function ignoreAfterDrag(): boolean {
    if (!dragged.current) return false;
    dragged.current = false;
    return true;
  }

  function step(delta: number) {
    if (ignoreAfterDrag()) return;

    const next = photoIndex + delta;
    if (next < 0 || next >= count) return;

    onPhotoIndex(next);
  }

  const offset = flying ? (flying === "hi" ? 480 : -480) : dx;
  const hint = Math.min(Math.abs(dx) / SWIPE_THRESHOLD, 1);

  return (
    <article
      ref={articleRef}
      aria-label={`${card.displayName}, a match`}
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onPointerUp={handlePointerEnd}
      onPointerCancel={handlePointerEnd}
      style={{
        transform: `translateX(${offset}px) rotate(${offset / 24}deg)`,
        transition: captured.current ? "none" : `transform ${FLY_MS}ms ease-out`,
        // Vertical scrolling stays with the browser; sideways is ours.
        touchAction: "pan-y",
      }}
      className="relative select-none overflow-hidden rounded-[24px] bg-surface-1"
    >
      <div className="relative aspect-[350/318] w-full bg-surface-2">
        {url ? (
          // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
          <img
            decoding="async"
            src={url}
            alt={`Photo ${photoIndex + 1} of ${count} of ${card.displayName}`}
            draggable={false}
            onError={() => onPhotoError(photoIndex)}
            className="size-full object-cover"
          />
        ) : (
          <div
            aria-hidden="true"
            className="flex size-full items-center justify-center bg-accent-fill text-6xl font-extrabold text-on-accent"
          >
            {card.displayName.slice(0, 1).toUpperCase()}
          </div>
        )}

        {count > 1 ? (
          <>
            <div
              aria-hidden="true"
              className="absolute inset-x-3 top-2.5 flex gap-1"
            >
              {Array.from({ length: count }, (_, index) => (
                <span
                  key={index}
                  className={[
                    "h-[3px] flex-1 rounded-sm bg-white",
                    index === photoIndex ? "opacity-100" : "opacity-45",
                  ].join(" ")}
                />
              ))}
            </div>

            <button
              type="button"
              aria-label="Previous photo"
              onClick={() => step(-1)}
              className="absolute left-0 top-0 h-full w-1/2 cursor-pointer bg-transparent"
            />
            <button
              type="button"
              aria-label="Next photo"
              onClick={() => step(1)}
              className="absolute right-0 top-0 h-full w-1/2 cursor-pointer bg-transparent"
            />
          </>
        ) : null}

        {/* What letting go will do, fading in as the card moves. */}
        <span
          aria-hidden="true"
          style={{ opacity: dx > 0 ? hint : 0 }}
          className="pointer-events-none absolute left-4 top-6 rounded-full bg-accent-fill px-3 py-1 text-sm font-extrabold text-on-accent"
        >
          Connect
        </span>
        <span
          aria-hidden="true"
          style={{ opacity: dx < 0 ? hint : 0 }}
          className="pointer-events-none absolute right-4 top-6 rounded-full bg-bg px-3 py-1 text-sm font-extrabold text-text"
        >
          Pass
        </span>
      </div>

      <div className="px-4 pb-4 pt-3.5">
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0">
            {/*
              The name opens the same view as "See more": there is no separate page
              for a member's profile, by design (a member is never addressed by an id
              on the client, and nobody's profile is readable by anybody else), so the
              expanded card IS their profile: every photo they allow, what they do in
              music, their prompt, what you share. It goes through the same
              ignoreAfterDrag() as the other taps, so the click that ends a swipe never
              opens it. py-2 and -my-2 make the tap target 44 px tall without moving
              anything.
            */}
            <h2 className="text-[22px] font-extrabold">
              <button
                type="button"
                onClick={() => {
                  if (ignoreAfterDrag()) return;
                  onExpand();
                }}
                aria-label={`${card.displayName}, see more`}
                className="-my-2 block max-w-full cursor-pointer truncate py-2 text-left font-extrabold hover:underline"
              >
                {card.displayName}
              </button>
            </h2>
            {/* 0037: only where my_matches() said the person is verified. */}
            {card.verified ? <OauBadge className="mt-1" /> : null}
          </div>
          <button
            type="button"
            onClick={() => {
              if (ignoreAfterDrag()) return;
              onExpand();
            }}
            className="flex h-11 shrink-0 items-center gap-1 text-sm font-bold text-accent-text"
          >
            See more
            <ChevronDown aria-hidden="true" size={16} strokeWidth={2.4} />
          </button>
        </div>

        <CourseLevelLine course={card.course} level={card.level} className="mt-1" />
        <SkillChips skills={card.musicSkills} className="mt-2.5" />

        {card.intents.length > 0 ? (
          <div className="mt-2.5">
            <IntentChips intents={card.intents} />
          </div>
        ) : null}

        {/*
          The reason is rendered exactly as 0027 composed it, as a text child
          and never as markup. It is music only by construction: an intent can
          lift somebody up the stack but is never named here.
        */}
        {card.reason ? (
          <p className="mt-3 flex gap-2 text-sm leading-[1.45]">
            <Music2
              aria-hidden="true"
              size={16}
              strokeWidth={2.2}
              className="mt-0.5 shrink-0 text-accent-text"
            />
            {card.reason}
          </p>
        ) : null}
      </div>
    </article>
  );
}
