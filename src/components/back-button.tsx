"use client";

import { useRouter } from "next/navigation";
import { ChevronDown, ChevronLeft } from "lucide-react";

type BackButtonProps = {
  label: string;
  direction?: "left" | "down";
  /** Where to go when there is no history to step back into. */
  fallbackHref?: string;
};

/**
 * The round back control used by Now Playing and the artist page.
 *
 * history.back() when there is history, otherwise a push to a sensible parent.
 * A deep link into either screen has nothing behind it, and leaving the app on
 * the first tap is worse than landing on the feed.
 */
export function BackButton({
  label,
  direction = "left",
  fallbackHref = "/feed",
}: BackButtonProps) {
  const router = useRouter();
  const Icon = direction === "down" ? ChevronDown : ChevronLeft;

  return (
    <button
      type="button"
      aria-label={label}
      onClick={() => {
        if (window.history.length > 1) router.back();
        else router.push(fallbackHref);
      }}
      className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
    >
      <Icon aria-hidden="true" size={22} strokeWidth={2} />
    </button>
  );
}
