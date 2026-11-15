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
 * The bottom sheet the safety screens share: a scrim, a panel pinned to the
 * bottom of the column, a modal dialog.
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
        className="relative max-h-[92dvh] w-full max-w-[480px] overflow-y-auto overscroll-contain rounded-t-3xl bg-bg px-5 pb-[max(1.5rem,env(safe-area-inset-bottom))] pt-2.5 text-text outline-none"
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
