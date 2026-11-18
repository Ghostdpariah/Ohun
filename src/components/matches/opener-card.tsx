"use client";

import { useEffect, useRef, useState } from "react";
import { Check, Copy } from "lucide-react";

/**
 * "Not sure what to say?" and a suggested first line with a Copy button.
 *
 * The line is built on the device (src/lib/matches/opener.ts) and is not stored anywhere.
 * Copy uses the clipboard where the browser offers it and says so when it cannot, so nobody
 * believes something was copied that was not. "Copied" reads out to a screen reader and goes
 * back after two seconds.
 */
export function OpenerCard({ line }: { line: string }) {
  const [state, setState] = useState<"idle" | "copied" | "failed">("idle");
  const timer = useRef<number | null>(null);

  useEffect(
    () => () => {
      if (timer.current !== null) window.clearTimeout(timer.current);
    },
    [],
  );

  async function copy() {
    let next: "copied" | "failed" = "failed";

    try {
      await navigator.clipboard.writeText(line);
      next = "copied";
    } catch {
      // No clipboard permission or API: say so below.
    }

    setState(next);

    if (timer.current !== null) window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setState("idle"), 2000);
  }

  return (
    <div className="mt-5 rounded-2xl bg-surface-2 px-4 py-3.5 text-left">
      <p className="text-[13px] font-extrabold text-muted">Not sure what to say?</p>
      <p className="mt-1.5 text-[15px] font-bold leading-[1.45]">
        &ldquo;{line}&rdquo;
      </p>

      <button
        type="button"
        onClick={copy}
        className="mt-2.5 inline-flex h-11 items-center gap-1.5 rounded-full bg-surface-1 px-4 text-sm font-bold text-text"
      >
        {state === "copied" ? (
          <Check aria-hidden="true" size={16} strokeWidth={2.6} />
        ) : (
          <Copy aria-hidden="true" size={16} strokeWidth={2.2} />
        )}
        {state === "copied" ? "Copied" : "Copy"}
      </button>

      <span role="status" className="sr-only">
        {state === "copied"
          ? "Copied to the clipboard"
          : state === "failed"
            ? "Could not copy. Select the text instead."
            : ""}
      </span>

      {state === "failed" ? (
        <p className="mt-1.5 text-xs text-muted">
          Could not copy. Press and hold the line to select it.
        </p>
      ) : null}
    </div>
  );
}
