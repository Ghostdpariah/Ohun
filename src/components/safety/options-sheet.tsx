"use client";

import { useId } from "react";
import { BottomSheet } from "@/components/safety/bottom-sheet";

type Props = {
  open: boolean;
  /** The person or artist the sheet is about. */
  title: string;
  /**
   * The Report row, drawn above Block. Absent when a surface cannot file a
   * report, and then the sheet is Block and Cancel exactly as it was.
   */
  onReport?: () => void;
  reportLabel?: string;
  reportHint?: string;
  /** The line under "Block ...", which says what it will do on THIS screen. */
  blockHint: string;
  blockLabel: string;
  onBlock: () => void;
  onClose: () => void;
};

/**
 * The options sheet from a Connections row and from an artist page.
 *
 * Report (when the caller can file one), Block and Cancel. Report sits above a
 * divider, Block below it, as the design draws them: the gentler act first, and
 * the one that cannot be taken back by a manager last. A caller that passes no
 * onReport gets the sheet it had before reports existed, with no dead row.
 */
export function OptionsSheet({
  open,
  title,
  onReport,
  reportLabel,
  reportHint,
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

      {onReport ? (
        <>
          <button
            type="button"
            onClick={onReport}
            className="flex min-h-[60px] w-full items-center gap-3.5 px-1 py-2 text-left"
          >
            <svg
              width="22"
              height="22"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
              aria-hidden="true"
              className="shrink-0"
            >
              <path d="M5 21V4M5 4h11l-2 4 2 4H5" />
            </svg>
            <span>
              <span className="block text-base font-extrabold">
                {reportLabel}
              </span>
              <span className="mt-0.5 block text-[13px] font-medium leading-[1.35] text-muted">
                {reportHint}
              </span>
            </span>
          </button>

          <div aria-hidden="true" className="h-px bg-border" />
        </>
      ) : null}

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
