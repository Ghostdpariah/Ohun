"use client";

import { useOptimistic, useState, useTransition } from "react";
import { setSlotVisibility } from "@/app/(shell)/profile/slot-actions";
import {
  SLOT_VISIBILITY_HINTS,
  SLOT_VISIBILITY_LABELS,
  nextVisibility,
  type SlotVisibility,
} from "@/lib/profile/photo-slots";
import { cn } from "@/lib/utils";

/**
 * "Visible to: Everyone — change", sitting under a photo, tapping to cycle.
 *
 * This control is not allowed to move into a menu. The slot default is
 * 'everyone' (0022), and a permissive default is only fair if the setting is
 * in front of the person at the moment they add the photo. Hiding it behind a
 * tap would make the default a trap.
 *
 * The cycle order lives in SLOT_VISIBILITIES and is read through
 * nextVisibility(), so this file never restates the sequence.
 *
 * ---- why the value can move before the server answers --------------------
 *
 * useOptimistic shows the new label on tap and, if the action fails, drops
 * back to the value the server last sent. That is the right direction to fail
 * in: the label always ends up showing what is stored, never what was
 * attempted.
 */
export function VisibilityControl({
  slot,
  visibility,
  showHint = false,
}: {
  slot: number;
  visibility: SlotVisibility;
  /** The onboarding step has room to say what each setting means; the grid does not. */
  showHint?: boolean;
}) {
  const [pending, startTransition] = useTransition();
  const [shown, setShown] = useOptimistic(visibility);
  const [error, setError] = useState<string | null>(null);

  function handleTap() {
    // Ignored rather than queued while a save is in flight. Two requests
    // racing could land in either order and store the one the person did not
    // stop on; ignoring costs them a tap and never stores the wrong answer.
    if (pending) return;

    // Computed from the prop, not from `shown`: with taps ignored while
    // pending, the prop is the last value the server confirmed.
    const next = nextVisibility(visibility);
    setError(null);

    startTransition(async () => {
      setShown(next);
      const result = await setSlotVisibility(slot, next);
      if (!result.ok) setError(result.error);
    });
  }

  return (
    <>
      <button
        type="button"
        onClick={handleTap}
        aria-busy={pending || undefined}
        className={cn(
          "mt-2 flex h-11 w-full flex-col justify-center rounded-input px-2.5 text-left",
          "bg-surface-1 transition-colors hover:bg-surface-2",
          pending && "opacity-60",
        )}
      >
        {/* Inside the button, so the accessible name says which photo this is
            while the visible label stays exactly what the design asks for. */}
        <span className="sr-only">Photo {slot}: </span>
        <span className="text-[11px] leading-[1.25] text-muted">
          Visible to:
        </span>
        <span className="truncate text-[13px] font-extrabold leading-[1.25]">
          {SLOT_VISIBILITY_LABELS[shown]}
          <span className="font-bold text-muted"> — change</span>
        </span>
      </button>

      {showHint ? (
        <p className="mt-1.5 text-[13px] leading-[1.45] text-muted">
          {SLOT_VISIBILITY_HINTS[shown]}
        </p>
      ) : null}

      {error ? (
        <p role="alert" className="mt-1 text-[12px] leading-[1.35] text-danger">
          {error}
        </p>
      ) : null}
    </>
  );
}
