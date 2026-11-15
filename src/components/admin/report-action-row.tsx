"use client";

import { useActionState } from "react";
import {
  reportAction,
  type ReportActionState,
} from "@/app/admin/reports/actions";
import { REPORT_FIELDS, type ReportsTab } from "@/lib/reports/constants";

const INITIAL: ReportActionState = { status: "idle" };

type Props = {
  title: string;
  subtitle: string;
  /** What the single button says, and what it asks the action to do. */
  buttonLabel: string;
  intent: "reverse" | "lift";
  /** reverse: the takedown. */
  takedownId?: string;
  /** reverse: "track" or "photo", so the owner is told the right thing. */
  itemType?: "track" | "photo";
  /** lift: the member. */
  subjectId?: string;
  tab: ReportsTab;
  note?: string;
};

/**
 * A row with one admin-only button: Reverse a takedown, or Lift a suspension.
 *
 * Both are the gentle direction (they give somebody something back, and each can
 * be undone by acting again), so neither needs the second tap that taking down
 * does. Both email the owner, and neither needs the manager to be told who
 * reported, because neither knows.
 *
 * The design draws only Reverse, and only for a track under the Closed tab.
 * Photos and suspensions have no screen, and without one an admin could undo
 * neither without the SQL editor, so they get this same row.
 */
export function ReportActionRow({
  title,
  subtitle,
  buttonLabel,
  intent,
  takedownId,
  itemType,
  subjectId,
  tab,
  note,
}: Props) {
  const [state, formAction, pending] = useActionState(reportAction, INITIAL);

  return (
    <li className="rounded-[20px] bg-surface-1 p-4">
      <p className="text-[15px] font-extrabold">{title}</p>
      <p className="mt-0.5 text-[13px] leading-[1.4] text-muted">{subtitle}</p>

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

      <form action={formAction}>
        <input type="hidden" name={REPORT_FIELDS.tab} value={tab} />
        {takedownId ? (
          <input type="hidden" name={REPORT_FIELDS.takedownId} value={takedownId} />
        ) : null}
        {itemType ? (
          <input type="hidden" name={REPORT_FIELDS.itemType} value={itemType} />
        ) : null}
        {subjectId ? (
          <input type="hidden" name={REPORT_FIELDS.subjectId} value={subjectId} />
        ) : null}

        <button
          type="submit"
          name={REPORT_FIELDS.intent}
          value={intent}
          disabled={pending}
          className="mt-2.5 h-11 rounded-full border-2 border-border bg-bg px-4 text-sm font-bold text-text transition-opacity disabled:opacity-60"
        >
          {pending ? "Working…" : buttonLabel}
        </button>
      </form>

      {note ? <p className="mt-1.5 text-xs text-muted">{note}</p> : null}
    </li>
  );
}
