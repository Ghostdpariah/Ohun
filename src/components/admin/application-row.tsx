"use client";

import { useActionState } from "react";
import { decide, type DecideState } from "@/app/admin/artist-requests/actions";
import { DECIDE_FIELDS, type PendingApplication } from "@/lib/artists/constants";

const INITIAL: DecideState = { status: "idle" };

/**
 * One application, with the two decisions.
 *
 * Both buttons submit one form and differ only in the value they send, which
 * is why `approved` is "1"/"0" rather than a checkbox: presence cannot express
 * "decline".
 *
 * The decline button is drawn quieter than approve, and both say what they do
 * rather than just "Yes"/"No". Approving creates an artist and there is no
 * undo, so the two must not be a pair of identical-looking taps.
 *
 * The error reports here, beside the row it came from, rather than in a banner
 * at the top of a queue of twenty — which is the same reason LinkRow has its
 * own useActionState. A SUCCESS does not report here: the row leaves the queue
 * and the page says which way it went (see the note in actions.ts).
 */
export function ApplicationRow({
  application,
  appliedAgo,
}: {
  application: PendingApplication;
  /**
   * created_at, already turned into a phrase by the page. Formatted there
   * rather than here because a date formatted in a client component has to
   * match the server's output byte for byte or React reports a hydration
   * mismatch.
   */
  appliedAgo: string | null;
}) {
  const [state, formAction, pending] = useActionState(decide, INITIAL);

  return (
    <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
      {/*
        The artist name is the heading because it is what the decision is
        about. 0024 checks it for length and control characters and NOT for
        markup, exactly as 0009 does for artists.artist_name — it is safe here
        because it is a JSX text child, which React escapes on the way to the
        DOM, and it must never become anything else.
      */}
      <p className="text-[17px] font-extrabold leading-[1.25]">
        {application.artist_name}
      </p>

      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        {application.display_name}
        {appliedAgo ? ` · applied ${appliedAgo}` : null}
      </p>

      {state.status === "error" ? (
        <div
          role="alert"
          className="mt-3 rounded-input border border-danger px-3 py-2.5"
        >
          <p className="text-[13px] font-bold text-danger">{state.title}</p>
          <p className="mt-0.5 text-[13px] leading-[1.45] text-danger">
            {state.message}
          </p>
        </div>
      ) : null}

      <form action={formAction} className="mt-3 flex gap-2">
        <input
          type="hidden"
          name={DECIDE_FIELDS.applicationId}
          value={application.id}
        />

        <button
          type="submit"
          name={DECIDE_FIELDS.approved}
          value="1"
          disabled={pending}
          className="h-11 flex-1 rounded-full bg-accent-fill text-sm font-extrabold text-on-accent transition-opacity disabled:opacity-60"
        >
          {pending ? "Working…" : "Make them an artist"}
        </button>

        <button
          type="submit"
          name={DECIDE_FIELDS.approved}
          value="0"
          disabled={pending}
          className="h-11 shrink-0 rounded-full bg-surface-2 px-4 text-sm font-bold text-text transition-colors hover:bg-surface-3 disabled:opacity-60"
        >
          Decline
        </button>
      </form>
    </div>
  );
}
