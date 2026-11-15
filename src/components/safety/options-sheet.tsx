"use client";

import { useId } from "react";
import { BottomSheet } from "@/components/safety/bottom-sheet";

type Props = {
  open: boolean;
  /** The person or artist the sheet is about. */
  title: string;
  /** The line under "Block ...", which says what it will do on THIS screen. */
  blockHint: string;
  blockLabel: string;
  onBlock: () => void;
  onClose: () => void;
};

/**
 * The options sheet from a Connections row and from an artist page.
 *
 * It holds Block and Cancel, and nothing else, on purpose. The design also draws
 * a "Report" row above the divider; that row is not here because reports do not
 * exist yet (0030), and a row that goes nowhere is worse than none. When they
 * land it is one more button above the divider, and this file is the only place
 * it goes.
 */
export function OptionsSheet({
  open,
  title,
  blockHint,
  blockLabel,
  onBlock,
  onClose,
}: Props) {
  const titleId = useId();

  return (
    <BottomSheet open={open} titleId={titleId} onClose={onClose}>
      <h2 id={titleId} className="mb-1.5 text-lg font-extrabold">
        {title}
      </h2>

      <button
        type="button"
        onClick={onBlock}
        className="flex min-h-[60px] w-full items-center gap-3.5 px-1 py-2 text-left text-danger"
      >
        <svg
          width="22"
          height="22"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="2"
          strokeLinecap="round"
          aria-hidden="true"
          className="shrink-0"
        >
          <circle cx="12" cy="12" r="8.5" />
          <path d="M6 6l12 12" />
        </svg>
        <span>
          <span className="block text-base font-extrabold">{blockLabel}</span>
          <span className="mt-0.5 block text-[13px] font-medium leading-[1.35] text-muted">
            {blockHint}
          </span>
        </span>
      </button>

      <button
        type="button"
        onClick={onClose}
        className="mt-3 h-[52px] w-full rounded-full border-2 border-border bg-bg text-[15px] font-bold text-text"
      >
        Cancel
      </button>
    </BottomSheet>
  );
}
