"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { X } from "lucide-react";
import {
  NUDGE_DISMISS_DAYS,
  NUDGE_STORAGE_KEY,
  VERIFY_HEADLINE,
  VERIFY_PATH,
} from "@/lib/verification/constants";

/**
 * The banner above Matches and Profile until the member is verified: one line, a link to
 * the verification screen, and a dismiss that lasts seven days.
 *
 * The dismissal lives in this browser's localStorage and nowhere else (it is a nicety, not
 * a setting): another phone shows it again, and so does clearing site data. Every read
 * and write is guarded, because storage can be blocked or empty, and the banner then simply
 * shows. It renders nothing until it has looked, so a dismissed banner never flashes on
 * first paint.
 *
 * The caller decides WHETHER to draw it (only when my_oau_status() says the member is not
 * verified, and not at all when it cannot be read); this decides only whether it has been
 * dismissed.
 */
export function VerifyNudge({ className = "" }: { className?: string }) {
  const [visible, setVisible] = useState(false);

  useEffect(() => {
    let until = 0;

    try {
      until = Number(window.localStorage.getItem(NUDGE_STORAGE_KEY)) || 0;
    } catch {
      // Blocked storage: show the banner.
    }

    // Storage can only be read after mount, which is why this is an effect.
    setVisible(Date.now() >= until);
  }, []);

  if (!visible) return null;

  function dismiss() {
    try {
      window.localStorage.setItem(
        NUDGE_STORAGE_KEY,
        String(Date.now() + NUDGE_DISMISS_DAYS * 24 * 60 * 60 * 1000),
      );
    } catch {
      // Nothing to remember it with: hide it for this visit.
    }

    setVisible(false);
  }

  return (
    <div
      className={`flex items-center rounded-2xl bg-surface-1 pl-4 ${className}`}
    >
      <Link
        href={VERIFY_PATH}
        className="flex min-h-11 flex-1 flex-col justify-center py-2 text-[13px] leading-[1.35]"
      >
        <span className="font-bold text-accent-text">
          {VERIFY_HEADLINE}
        </span>
        <span className="text-muted">Verified people rank higher in Matches</span>
      </Link>
      <button
        type="button"
        onClick={dismiss}
        aria-label="Hide for 7 days"
        className="flex size-11 shrink-0 items-center justify-center text-muted"
      >
        <X aria-hidden="true" size={18} strokeWidth={2.2} />
      </button>
    </div>
  );
}
