"use client";

import { useId, useState } from "react";
import { BottomSheet } from "@/components/safety/bottom-sheet";
import { blockMember } from "@/lib/blocks/client";
import { firstName } from "@/lib/blocks/names";
import type { BlockSource } from "@/lib/blocks/types";

type Props = {
  open: boolean;
  source: BlockSource;
  /**
   * The handle block_member() takes for `source`: an offer id, a connection id
   * or an artist id. Never a profile id; the client never has one.
   */
  refId: string;
  displayName: string;
  onClose: () => void;
  /**
   * The block is in place, or was already (P0050). Either way the person is gone
   * from where the member is, and the caller removes them without a reload.
   */
  onBlocked: () => void;
};

/**
 * What blocking does, in the words each entry point needs. The connection copy
 * is the design's; the other two say the same three things about their own case.
 *
 * "You won't appear in each other's matches again" is the offer line because an
 * unblocked pair never returns to a stack (0029, ruling 2): a member who blocks
 * from a card and later unblocks should not be surprised.
 */
function copyFor(source: BlockSource, label: string): string[] {
  switch (source) {
    case "connection":
      return [
        "You won’t see each other anywhere on Ohun: matches, music, profiles.",
        "Your connection ends for good, even if you unblock later.",
        `${label} isn’t told.`,
      ];
    case "offer":
      return [
        "You won’t see each other anywhere on Ohun: matches, music, profiles.",
        "Even if you unblock later, you won’t appear in each other’s matches again.",
        `${label} isn’t told.`,
      ];
    case "artist":
      return [
        "You won’t see each other anywhere on Ohun: music, pages, matches.",
        "Any follows between you end.",
        `${label} isn’t told.`,
      ];
  }
}

/**
 * "Block <name>?": the one confirmation every entry point goes through, and the
 * only place block_member() is called from the UI.
 *
 * It owns the write, so the three entry points cannot disagree about errors:
 *   ok or gone (P0050)  onBlocked(), and the caller removes the person
 *   signed out (P0031)  a full navigation to the same page, so the proxy decides
 *                       where a signed-out or profile-less session goes
 *   anything else       a line in the sheet, and the member can try again
 */
export function BlockConfirmSheet({
  open,
  source,
  refId,
  displayName,
  onClose,
  onBlocked,
}: Props) {
  const titleId = useId();
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);

  // An artist keeps their whole stage name; a person is addressed by first name.
  const label = source === "artist" ? displayName : firstName(displayName);

  async function confirm() {
    if (busy) return;

    setBusy(true);
    setFailed(false);

    const result = await blockMember(source, refId);

    if (result.status === "ok" || result.status === "gone") {
      setBusy(false);
      onBlocked();
      return;
    }

    if (result.status === "signed_out") {
      // Not router.refresh(): a redirect out of a refresh is not reliably
      // followed. A real navigation is, and the proxy does the deciding.
      window.location.assign(
        `${window.location.pathname}${window.location.search}`,
      );
      return;
    }

    setBusy(false);
    setFailed(true);
  }

  function close() {
    if (busy) return;
    setFailed(false);
    onClose();
  }

  return (
    <BottomSheet open={open} titleId={titleId} onClose={close} busy={busy}>
      <h2 id={titleId} className="text-[22px] font-extrabold">
        Block {label}?
      </h2>

      <ul className="mt-3.5 flex flex-col gap-2.5">
        {copyFor(source, label).map((line) => (
          <li key={line} className="flex gap-2.5 text-sm leading-[1.45]">
            <span
              aria-hidden="true"
              className="mt-2 size-1.5 shrink-0 rounded-full bg-muted"
            />
            {line}
          </li>
        ))}
      </ul>

      {failed ? (
        <p role="alert" className="mt-3.5 text-[13px] font-bold text-danger">
          {"That didn’t go through. Try again."}
        </p>
      ) : null}

      <button
        type="button"
        onClick={() => void confirm()}
        disabled={busy}
        className="mt-[22px] h-[52px] w-full rounded-full bg-danger text-[15px] font-extrabold text-bg transition-opacity disabled:opacity-60"
      >
        {busy ? "Blocking…" : `Block ${label}`}
      </button>

      <button
        type="button"
        onClick={close}
        disabled={busy}
        className="mt-2.5 h-[52px] w-full rounded-full border-2 border-border bg-bg text-[15px] font-bold text-text disabled:opacity-60"
      >
        Cancel
      </button>
    </BottomSheet>
  );
}
