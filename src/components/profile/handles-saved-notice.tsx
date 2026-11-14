"use client";

import { useEffect, useState } from "react";
import { Check } from "lucide-react";
import { HANDLES_SAVED_PARAM } from "@/lib/matches/handles";

/** Long enough to read one short sentence, short enough to be gone. */
const VISIBLE_MS = 4000;

/**
 * "Handles saved", on the page a save returns to.
 *
 * The page decides whether to render this, from the closed value saved=handles,
 * and nothing from the URL is ever shown: the words are fixed here.
 *
 * It is brief on purpose, and it takes the parameter out of the address bar as
 * soon as it mounts. Without that, reloading the page, or sharing its address,
 * would announce a save that happened some other time. replaceState is
 * understood by the App Router, so this changes the URL without a request and
 * without remounting anything.
 */
export function HandlesSavedNotice() {
  const [visible, setVisible] = useState(true);

  useEffect(() => {
    const url = new URL(window.location.href);

    if (url.searchParams.has(HANDLES_SAVED_PARAM)) {
      url.searchParams.delete(HANDLES_SAVED_PARAM);
      window.history.replaceState(
        window.history.state,
        "",
        `${url.pathname}${url.search}${url.hash}`,
      );
    }

    const timer = window.setTimeout(() => setVisible(false), VISIBLE_MS);

    return () => window.clearTimeout(timer);
  }, []);

  if (!visible) return null;

  return (
    <p
      role="status"
      className="mb-3 flex min-h-11 items-center gap-2 rounded-2xl bg-surface-1 px-4 text-[13px] font-bold text-text"
    >
      <Check
        aria-hidden="true"
        size={16}
        strokeWidth={2.6}
        className="shrink-0 text-accent-text"
      />
      Handles saved
    </p>
  );
}
