"use client";

import {
  useEffect,
  useRef,
  useSyncExternalStore,
  type KeyboardEvent,
  type ReactNode,
} from "react";
import { createPortal } from "react-dom";

type Props = {
  open: boolean;
  /** The id of the heading inside `children`, for aria-labelledby. */
  titleId: string;
  /** Close: the scrim, Escape and Cancel all end up here. */
  onClose: () => void;
  /** While true nothing can dismiss the sheet: a write is in flight. */
  busy?: boolean;
  children: ReactNode;
};

const FOCUSABLE =
  'button:not([disabled]), a[href], input:not([disabled]), [tabindex]:not([tabindex="-1"])';

const subscribe = () => () => {};

/**
 * THE BACK BUTTON CLOSES THE SHEET. On Android the system back button (and a
 * swipe from the edge) goes back in history, and a sheet is not a page: without
 * this it would leave the screen the sheet was opened from. While any sheet is
 * open there is ONE extra history entry that belongs to the sheets; going back
 * consumes it and closes the top sheet instead of leaving the page.
 *
 * It is shared by every sheet, in this module, because sheets hand over to each
 * other (the options sheet closes as the confirmation opens, in the same
 * commit) and one entry per sheet would race. The entry is given back, with
 * history.back(), only when the last sheet has closed some other way (the scrim,
 * Escape, Cancel, a finished action), and only if it is still the current entry,
 * so a close that is followed by a navigation (router.replace) never pops past
 * the page it replaced. The check is deferred one tick so a hand-over keeps it.
 *
 * Back while a write is in flight is refused, like the scrim: the entry is put
 * back so the next press is still the sheet's.
 */
type SheetEntry = { close: () => boolean };

const openSheets: SheetEntry[] = [];
let ownsHistoryEntry = false;

function onPopState() {
  // The browser has just consumed the entry the sheets pushed.
  ownsHistoryEntry = false;
  window.removeEventListener("popstate", onPopState);

  const top = openSheets[openSheets.length - 1];
  if (!top) return;

  const closed = top.close();

  // Another sheet is still open under it, or this one refused to close: keep an
  // entry in place so the next back press is also the sheets'.
  if (!closed || openSheets.length > 1) claimHistoryEntry();
}

function claimHistoryEntry() {
  if (ownsHistoryEntry) return;

  window.history.pushState({ ohunSheet: true }, "");
  ownsHistoryEntry = true;
  window.addEventListener("popstate", onPopState);
}

function registerSheet(entry: SheetEntry) {
  openSheets.push(entry);
  claimHistoryEntry();
}

function releaseSheet(entry: SheetEntry) {
  const index = openSheets.indexOf(entry);
  if (index >= 0) openSheets.splice(index, 1);

  window.setTimeout(() => {
    if (openSheets.length > 0 || !ownsHistoryEntry) return;

    ownsHistoryEntry = false;
    window.removeEventListener("popstate", onPopState);

    if (window.history.state?.ohunSheet) window.history.back();
  }, 0);
}

/**
 * The bottom sheet the safety screens share: a scrim, a panel pinned to the
 * bottom of the column, a modal dialog.
 *
 * The sheet is as tall as its content up to the screen less the top safe area,
 * and scrolls inside itself beyond that, so a long sheet on a short phone is
 * never cut off. dvh, not vh: on a phone vh is the tallest the screen gets with
 * the browser bars away, which is taller than what is on screen. The bottom
 * padding keeps the last control clear of the home indicator or gesture bar. On a
 * wide screen it lifts to the card's bottom edge and takes its rounded corners.
 *
 * It is rendered into document.body, not where it is used. The signed-in shell
 * scrolls inside a box with overflow, and a fixed element inside that box is
 * clipped to it on some browsers; the body is the one place a full-screen layer
 * is never clipped. The panel keeps the app's 480px column, so on a wide screen
 * it sits under the app and not across the window.
 *
 * Focus moves into the panel when it opens, Tab stays inside it, Escape closes
 * it, and focus goes back to whatever opened it, so a keyboard user is never
 * left behind a layer they cannot see.
 */
export function BottomSheet({
  open,
  titleId,
  onClose,
  busy = false,
  children,
}: Props) {
  const panelRef = useRef<HTMLDivElement | null>(null);
  const returnTo = useRef<HTMLElement | null>(null);

  // The latest props, for the back button, which is registered once per opening.
  const latest = useRef({ busy, onClose });
  useEffect(() => {
    latest.current = { busy, onClose };
  });

  // false on the server and during hydration, true afterwards, without an effect
  // that sets state.
  const ready = useSyncExternalStore(
    subscribe,
    () => true,
    () => false,
  );

  useEffect(() => {
    if (!open) return;

    returnTo.current =
      document.activeElement instanceof HTMLElement
        ? document.activeElement
        : null;

    panelRef.current?.focus();

    const trigger = returnTo.current;

    return () => {
      trigger?.focus();
    };
  }, [open]);

  useEffect(() => {
    if (!open) return;

    const entry: SheetEntry = {
      close: () => {
        if (latest.current.busy) return false;
        latest.current.onClose();
        return true;
      },
    };

    registerSheet(entry);

    return () => releaseSheet(entry);
  }, [open]);

  if (!open || !ready) return null;

  function onKeyDown(event: KeyboardEvent<HTMLDivElement>) {
    if (event.key === "Escape") {
      event.stopPropagation();
      if (!busy) onClose();
      return;
    }

    if (event.key !== "Tab") return;

    const panel = panelRef.current;
    if (!panel) return;

    const items = [...panel.querySelectorAll<HTMLElement>(FOCUSABLE)];

    if (items.length === 0) {
      event.preventDefault();
      return;
    }

    const first = items[0];
    const last = items[items.length - 1];
    const active = document.activeElement;

    if (event.shiftKey && (active === first || active === panel)) {
      event.preventDefault();
      last.focus();
    } else if (!event.shiftKey && active === last) {
      event.preventDefault();
      first.focus();
    }
  }

  return createPortal(
    <div
      className="fixed inset-0 z-50 flex items-end justify-center"
      onKeyDown={onKeyDown}
    >
      <div
        aria-hidden="true"
        onClick={busy ? undefined : onClose}
        className="absolute inset-0 touch-none bg-black/60"
      />

      <div
        ref={panelRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        className="relative max-h-[min(92dvh,calc(100dvh-env(safe-area-inset-top)-1rem))] w-full min-[769px]:mb-6 min-[769px]:rounded-b-[2rem] max-w-[480px] overflow-y-auto overscroll-contain rounded-t-3xl bg-bg px-5 pb-[max(1.5rem,env(safe-area-inset-bottom))] pt-2.5 text-text outline-none"
      >
        <div
          aria-hidden="true"
          className="mx-auto mb-3.5 h-[5px] w-10 rounded-full bg-border"
        />
        {children}
      </div>
    </div>,
    document.body,
  );
}
