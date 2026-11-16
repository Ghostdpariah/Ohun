"use client";

import { useId, useState } from "react";
import { Check, ChevronRight } from "lucide-react";
import { usePathname } from "next/navigation";
import { sendProblemReport } from "@/app/settings/problem-actions";
import { BottomSheet } from "@/components/safety/bottom-sheet";
import {
  PROBLEM_MAX,
  TRAIL_PATH,
  TRAIL_PREVIOUS_KEY,
} from "@/lib/support/constants";

/** The page before this one, from the trail, or null when it is not known. */
function readPreviousPath(): string | null {
  try {
    const value = window.sessionStorage.getItem(TRAIL_PREVIOUS_KEY);
    return value !== null && TRAIL_PATH.test(value) ? value : null;
  } catch {
    return null;
  }
}

/**
 * The "Report a problem" row in Settings, and the sheet it opens: a text box
 * (required, at most 1000 characters) and Send.
 *
 * What is sent, and where, is src/app/settings/problem-actions.ts: one email to
 * the team with the message, the member's display name, the page they came from,
 * the time in Lagos, their browser and the app version. The sheet says only what
 * a person needs: it is read, and it is sent.
 *
 * The result is two words: "Sent, thank you", or "Couldn't send, try again" with
 * the text still in the box, because losing what somebody just wrote is the one
 * way this can make a bad day worse.
 */
export function ReportProblemRow() {
  const pathname = usePathname();
  const titleId = useId();
  const textId = useId();

  const [open, setOpen] = useState(false);
  const [text, setText] = useState("");
  const [stage, setStage] = useState<"form" | "sent">("form");
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);

  const canSend = text.trim().length > 0 && !busy;

  function close() {
    if (busy) return;
    setOpen(false);
    setFailed(false);

    // A sent report is finished: the next time the sheet opens it is empty.
    if (stage === "sent") {
      setText("");
      setStage("form");
    }
  }

  async function send() {
    if (!canSend) return;

    setBusy(true);
    setFailed(false);

    let ok = false;

    try {
      const result = await sendProblemReport({
        message: text,
        previousPath: readPreviousPath(),
        currentPath: pathname,
      });
      ok = result.ok;
    } catch {
      ok = false;
    }

    setBusy(false);

    if (ok) setStage("sent");
    else setFailed(true);
  }

  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        aria-haspopup="dialog"
        className="flex h-14 w-full items-center gap-2 border-b border-border text-left text-[15px] font-bold"
      >
        <span className="flex-1">Report a problem</span>
        <ChevronRight aria-hidden="true" size={18} className="text-muted" />
      </button>

      <BottomSheet open={open} titleId={titleId} onClose={close} busy={busy}>
        {stage === "sent" ? (
          <div className="flex flex-col items-center pt-2 text-center">
            <Check
              aria-hidden="true"
              size={44}
              strokeWidth={2.4}
              className="text-accent-text"
            />
            <h2 id={titleId} className="mt-3 text-[22px] font-extrabold">
              Sent, thank you
            </h2>
            <button
              type="button"
              onClick={close}
              className="mt-5 h-[52px] w-full rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent"
            >
              Done
            </button>
          </div>
        ) : (
          <form
            onSubmit={(event) => {
              event.preventDefault();
              void send();
            }}
          >
            <h2 id={titleId} className="text-[22px] font-extrabold">
              Report a problem
            </h2>
            <p className="mt-1 text-[13px] leading-[1.45] text-muted">
              Tell us what went wrong. We read every message.
            </p>

            <label htmlFor={textId} className="mt-4 block text-sm font-extrabold">
              What happened?
            </label>
            <textarea
              id={textId}
              value={text}
              maxLength={PROBLEM_MAX}
              required
              rows={6}
              onChange={(event) => setText(event.target.value)}
              className="mt-2 block h-36 w-full resize-none rounded-[14px] border-2 border-border bg-bg px-3.5 py-3 text-[15px] leading-[1.4] text-text"
            />
            <p className="mt-1.5 text-right text-xs text-muted">
              {text.length}/{PROBLEM_MAX}
            </p>

            {failed ? (
              <p role="alert" className="mt-2 text-[13px] font-bold text-danger">
                Couldn’t send, try again
              </p>
            ) : null}

            <button
              type="submit"
              disabled={!canSend}
              className="mt-3 h-[52px] w-full rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent transition-opacity disabled:opacity-50"
            >
              {busy ? "Sending…" : "Send"}
            </button>

            <button
              type="button"
              onClick={close}
              disabled={busy}
              className="mt-2 h-11 w-full text-[15px] font-bold text-muted disabled:opacity-50"
            >
              Cancel
            </button>
          </form>
        )}
      </BottomSheet>
    </>
  );
}
