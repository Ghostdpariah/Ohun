/**
 * Tap versus drag on the match card, as numbers and rules with no React in them.
 *
 * ---- the problem this settles --------------------------------------------------
 *
 * The card used to call it a drag the first time the pointer had moved more than
 * 6 px sideways, and from then on swallowed the click that follows. A mouse holds
 * still for that. A fingertip does not: a perfectly ordinary tap on a photo half
 * can wobble 8 or 10 px between touching and lifting, so on a phone a tap on the
 * photo could be taken for the start of a swipe and do nothing.
 *
 * ---- the rule now ----------------------------------------------------------------
 *
 *   MOUSE   exactly as before. More than 6 px sideways is a drag, decided at once
 *           (the card starts to follow the pointer then), and nothing else counts.
 *   FINGER  (touch and pen) the card does not start to follow until the finger has
 *           gone further than any tap could, and whether the gesture was a TAP or a
 *           DRAG is decided when the finger LIFTS, from the total movement and how
 *           long it took: a quick touch may wobble more than a slow one, because a
 *           slow movement is somebody pulling the card.
 *
 * The follow distance is deliberately larger than the biggest tap tolerance, so a
 * card that has visibly moved is never also a tap. A finger that stayed under it
 * and lifted is a tap, whatever it did in between, and the click goes through.
 *
 * ---- the numbers are guesses ---------------------------------------------------------
 *
 * Fingertip wobble is commonly put at around 8 to 12 px, and platforms use touch
 * slop of that order, so these are in that range. They are [Guessing] and have not
 * been tried on a real phone: they are named here so that the iPhone test can move
 * them without anyone reading the component.
 */

export type PointerKind = "mouse" | "touch";

/** PointerEvent.pointerType is "mouse", "touch" or "pen". A pen is treated as a finger. */
export function pointerKindOf(pointerType: string): PointerKind {
  return pointerType === "mouse" ? "mouse" : "touch";
}

/** Mouse: movement beyond this is a drag. Unchanged from before this file existed. */
export const MOUSE_DRAG_START = 6;

/** Finger: the card starts to follow only past this. Larger than QUICK_TAP_SLOP. */
export const TOUCH_FOLLOW_START = 18;

/** A touch that lifts within this long is "quick". */
export const QUICK_TAP_MS = 300;

/** A quick touch is still a tap if it moved no further than this. */
export const QUICK_TAP_SLOP = 16;

/** A slower touch is a tap only if it hardly moved. */
export const SLOW_TAP_SLOP = 10;

/**
 * How far the pointer has gone. A mouse counts sideways movement only, as it
 * always did. A finger counts total movement, because a tap that slid up or down
 * is no more a tap for having slid in a direction the card ignores.
 */
export function travelOf(kind: PointerKind, dx: number, dy: number): number {
  return kind === "mouse" ? Math.abs(dx) : Math.hypot(dx, dy);
}

/** Whether the card should start to follow the pointer at this sideways offset. */
export function followStarts(kind: PointerKind, dx: number): boolean {
  return Math.abs(dx) > (kind === "mouse" ? MOUSE_DRAG_START : TOUCH_FOLLOW_START);
}

/**
 * Whether a finished gesture was a drag, from the most it travelled and how long
 * it lasted. True means the click that follows must be ignored.
 */
export function releasedAsDrag(
  kind: PointerKind,
  maxTravel: number,
  elapsedMs: number,
): boolean {
  if (kind === "mouse") return maxTravel > MOUSE_DRAG_START;

  return maxTravel > (elapsedMs <= QUICK_TAP_MS ? QUICK_TAP_SLOP : SLOW_TAP_SLOP);
}
