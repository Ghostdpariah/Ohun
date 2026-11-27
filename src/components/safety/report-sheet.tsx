"use client";

import { useId, useState } from "react";
import { Check } from "lucide-react";
import { submitReport } from "@/app/(shell)/report/actions";
import { BottomSheet } from "@/components/safety/bottom-sheet";
import { firstName } from "@/lib/blocks/names";
import {
  PERSON_REASONS,
  PERSON_REASON_KEYS,
  REPORT_DETAILS_MAX,
  REPORT_LIMITED_MESSAGE,
  TRACK_REASONS,
  TRACK_REASON_KEYS,
  type ReportSource,
} from "@/lib/reports/constants";

type Props = {
  open: boolean;
  /** "person" for an offer, a connection or an artist page; "track" for a track. */
  kind: "person" | "track";
  source: ReportSource;
  /** The offer, connection, artist or track id: never a person id. */
  refId: string;
  /** The person's display name, or the track's title. */
  name: string;
  /** Tracks only: who made it. Named in the subtitle and on the block checkbox. */
  artistName?: string;
  onClose: () => void;
  /**
   * The member has seen "Report sent" and pressed Done, or dismissed it. It says
   * whether they also blocked, so the caller can take the person off the screen
   * AFTER the confirmation has been read and not under it.
   */
  onFinished: (result: { alsoBlocked: boolean }) => void;
};

/**
 * What blocking does, said under the checkbox and again on "Report sent". The
 * person and artist wording are the design's; "offer" says the same thing about
 * a card.
 */
function blockLine(source: ReportSource): string {
  switch (source) {
    case "connection":
      return `You won’t see each other anywhere on Ohun. You can unblock in Settings, but your connection won’t come back.`;
    case "offer":
      return `You won’t see each other anywhere on Ohun. You can unblock in Settings, but you won’t appear in each other’s matches again.`;
    case "artist":
    case "track":
      return `Their music and page disappear for you, and you for them. You can unblock in Settings.`;
  }
}

/**
 * Report a person or a track, then "Report sent".
 *
 * One sheet with two stages, because the design's "Report sent" is the same
 * bottom sheet one tap later and the two share a trigger, a name and a block
 * choice. The form is the design's: reasons, a box, an "Also block" checkbox and
 * one button, with "We review every report." under it.
 *
 * ---- what the member is told, and not ---------------------------------------
 *
 * That the person will not know who reported them, and that we review every
 * report. Nothing about what happens next, how long it takes or what a manager
 * can see: none of that is promised. The reporter is stored and is never shown
 * to a manager (docs/DECISIONS.md, Safety (M5) 4), and this copy says only what
 * the database guarantees.
 *
 * ---- the box ----------------------------------------------------------------
 *
 * At most 500 characters, optional, and required for "Something else": Send is
 * disabled until that is true, and the server and the database check it again.
 * Whatever is typed is sent as text and is a JSX text child wherever it is shown.
 *
 * ---- states -----------------------------------------------------------------
 *
 *   gone (P0053)   what they were reporting is no longer there: the sheet says
 *                  so and offers Done, which takes it away
 *   signed out     a full navigation, so the proxy decides
 *   limited        ten reports an hour (0038): one line in the sheet, nothing was sent
 *   anything else  one line in the sheet, and the member can try again
 */
export function ReportSheet({
  open,
  kind,
  source,
  refId,
  name,
  artistName,
  onClose,
  onFinished,
}: Props) {
  const titleId = useId();
  const reasonName = useId();
  const detailsId = useId();
  const hintId = useId();

  const [stage, setStage] = useState<"form" | "done">("form");
  const [reason, setReason] = useState<string | null>(null);
  const [details, setDetails] = useState("");
  const [alsoBlock, setAlsoBlock] = useState(false);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [alsoBlocked, setAlsoBlocked] = useState(false);

  const isTrack = kind === "track";
  const reasons = isTrack ? TRACK_REASONS : PERSON_REASONS;
  const keys = isTrack ? TRACK_REASON_KEYS : PERSON_REASON_KEYS;

  // The person is addressed by first name, an artist and a track's maker by their
  // whole stage name, exactly as the block sheet does.
  const label = isTrack
    ? (artistName ?? "the artist")
    : source === "artist"
      ? name
      : firstName(name);

  const needsText = reason === "other";
  const textMissing = needsText && details.trim() === "";
  const canSend = reason !== null && !textMissing && !busy;

  async function send() {
    if (!canSend || reason === null) return;

    setBusy(true);
    setProblem(null);

    const result = await submitReport({
      source,
      ref: refId,
      reason,
      details,
      alsoBlock,
    });

    if (result.status === "ok") {
      setBusy(false);
      setAlsoBlocked(alsoBlock);
      setStage("done");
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

    if (result.status === "gone") {
      setProblem(
        isTrack
          ? "That track is no longer there, so there is nothing to report."
          : `${label} is no longer there, so there is nothing to report.`,
      );
    } else if (result.status === "limited") {
      setProblem(REPORT_LIMITED_MESSAGE);
    } else if (result.status === "invalid") {
      setProblem(
        result.field === "details"
          ? "Tell us a little about what happened, in 500 characters or fewer."
          : "Pick the reason that fits best.",
      );
    } else {
      setProblem("That didn’t go through. Try again.");
    }
  }

  function finish() {
    const blocked = stage === "done" && alsoBlocked;

    setStage("form");
    setReason(null);
    setDetails("");
    setAlsoBlock(false);
    setProblem(null);
    setAlsoBlocked(false);

    // A sheet closed before anything was sent has nothing to hand back.
    if (stage === "done") onFinished({ alsoBlocked: blocked });
    else onClose();
  }

  function close() {
    if (busy) return;
    finish();
  }

  return (
    <BottomSheet open={open} titleId={titleId} onClose={close} busy={busy}>
      {stage === "done" ? (
        <div className="flex flex-col items-center pt-2 text-center">
          <Check
            aria-hidden="true"
            size={44}
            strokeWidth={2.4}
            className="text-accent-text"
          />
          <h2 id={titleId} className="mt-3 text-[22px] font-extrabold">
            Report sent
          </h2>
          <p className="mt-2 text-sm leading-[1.5] text-muted">
            We review every report.{" "}
            {isTrack
              ? `${label} won’t know who sent it.`
              : `${label} won’t know it was you.`}
          </p>

          {alsoBlocked ? (
            <div className="mt-[18px] w-full rounded-2xl bg-surface-1 px-4 py-3.5 text-left text-sm leading-[1.5]">
              <strong className="font-extrabold">You blocked {label}.</strong>{" "}
              {blockLine(source)}
            </div>
          ) : null}

          <button
            type="button"
            onClick={finish}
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
          {isTrack ? (
            <>
              <h2 id={titleId} className="text-xl font-extrabold">
                Report “{name}”
              </h2>
              <p className="mt-0.5 text-[13px] text-muted">by {label}</p>
            </>
          ) : (
            <>
              <h2 id={titleId} className="text-[22px] font-extrabold">
                Report {name}
              </h2>
              <p className="mt-1 text-[13px] text-muted">
                {label} won’t know who reported them.
              </p>
            </>
          )}

          <fieldset className="mt-4">
            <legend className="mb-1.5 text-sm font-extrabold">
              What’s wrong?
            </legend>
            <div className="flex flex-col gap-0.5">
              {keys.map((key) => (
                <label
                  key={key}
                  className={[
                    "flex min-h-12 cursor-pointer items-center gap-3 rounded-[14px] px-3.5 text-[15px]",
                    reason === key
                      ? "bg-surface-1 font-bold"
                      : "font-medium",
                  ].join(" ")}
                >
                  <input
                    type="radio"
                    name={reasonName}
                    value={key}
                    checked={reason === key}
                    onChange={() => setReason(key)}
                    className="size-5 shrink-0 accent-[var(--accent-text)]"
                  />
                  {reasons[key]}
                </label>
              ))}
            </div>
          </fieldset>

          <div className="mt-3">
            <label htmlFor={detailsId} className="block text-sm font-extrabold">
              {isTrack ? "Anything we should know?" : "Tell us what happened"}
            </label>
            <textarea
              id={detailsId}
              value={details}
              maxLength={REPORT_DETAILS_MAX}
              onChange={(event) => setDetails(event.target.value)}
              aria-describedby={hintId}
              className="mt-2 block h-[84px] w-full resize-none rounded-[14px] border-2 border-border bg-bg px-3.5 py-3 text-[15px] leading-[1.4] text-text"
            />
            <div
              id={hintId}
              className="mt-1.5 flex justify-between text-xs text-muted"
            >
              <span>
                {needsText
                  ? "Needed for “Something else”."
                  : isTrack
                    ? "Optional. Where is the original, if you know?"
                    : "Optional, unless you pick “Something else”."}
              </span>
              <span>
                {details.length}/{REPORT_DETAILS_MAX}
              </span>
            </div>
          </div>

          <label className="mt-3.5 flex cursor-pointer gap-3 rounded-2xl bg-surface-1 p-3.5">
            <input
              type="checkbox"
              checked={alsoBlock}
              onChange={(event) => setAlsoBlock(event.target.checked)}
              className="mt-px size-[22px] shrink-0 accent-[var(--accent-text)]"
            />
            <span>
              <span className="block text-[15px] font-extrabold">
                Also block {label}
              </span>
              <span className="mt-[3px] block text-[13px] leading-[1.4] text-muted">
                {source === "connection"
                  ? "You won’t see each other anywhere on Ohun, and your connection ends for good."
                  : source === "offer"
                    ? "You won’t see each other anywhere on Ohun, and you won’t appear in each other’s matches again."
                    : "Their music and page disappear for you, and you disappear for them."}
              </span>
            </span>
          </label>

          {problem ? (
            <p role="alert" className="mt-3 text-[13px] font-bold text-danger">
              {problem}
            </p>
          ) : null}

          <button
            type="submit"
            disabled={!canSend}
            className="mt-4 h-[52px] w-full rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent transition-opacity disabled:opacity-50"
          >
            {busy ? "Sending…" : "Send report"}
          </button>

          <p className="mt-2.5 text-center text-xs text-muted">
            We review every report.
            {isTrack ? ` ${label} won’t know who sent it.` : null}
          </p>
        </form>
      )}
    </BottomSheet>
  );
}
