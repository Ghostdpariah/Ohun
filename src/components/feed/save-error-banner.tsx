"use client";

import { usePlayer } from "@/components/player/player-provider";

/**
 * The brief "that save did not work" line.
 *
 * Saves are written straight to the database from the client, so a failure
 * happens far from any form. Without somewhere to say so, a heart that flips
 * back would look like a bug in the app rather than a write that was refused.
 *
 * The provider clears the message after a few seconds; this only renders it.
 */
export function SaveErrorBanner() {
  const { saveError } = usePlayer();

  if (!saveError) return null;

  return (
    <p
      role="alert"
      className="mx-5 mb-2 rounded-input border border-danger px-3 py-2 text-[13px] leading-[1.45] text-danger"
    >
      {saveError}
    </p>
  );
}
