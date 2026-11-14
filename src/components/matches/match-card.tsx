"use client";

import { useRef, useState, type PointerEvent } from "react";
import { ChevronDown, Music2 } from "lucide-react";
import { IntentChips } from "@/components/matches/intent-chips";
import type { MatchCardData, MatchDetail } from "@/lib/matches/types";

/** How far a card has to travel before letting go counts as a decision. */
const SWIPE_THRESHOLD = 90;

/** Movement below this is a tap, not a drag, so the photo buttons still work. */
const DRAG_START = 6;

const FLY_MS = 180;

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
  const dxRef = useRef(0);
  const captured = useRef(false);
  /** True once a drag has happened, so the click that ends it is ignored. */
  const dragged = useRef(false);

  const count = detail?.photoCount ?? 0;
  const url = detail?.photoUrls[photoIndex] ?? null;

  function handlePointerDown(event: PointerEvent<HTMLDivElement>) {
    if (flying) return;
    startX.current = event.clientX;
    dxRef.current = 0;
    captured.current = false;
    dragged.current = false;
  }

  function handlePointerMove(event: PointerEvent<HTMLDivElement>) {
    if (startX.current === null || flying) return;

    const delta = event.clientX - startX.current;

    if (!captured.current && Math.abs(delta) > DRAG_START) {
      captured.current = true;
      dragged.current = true;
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
        <div className="flex items-center justify-between gap-2">
          <h2 className="min-w-0 truncate text-[22px] font-extrabold">
            {card.displayName}
          </h2>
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

        <IntentChips intents={card.intents} />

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
