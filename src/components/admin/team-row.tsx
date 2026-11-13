"use client";

import { useActionState } from "react";
import { changeRole, type TeamState } from "@/app/admin/team/actions";
import {
  TEAM_FIELDS,
  type TeamMember,
  type TeamRole,
} from "@/lib/artists/constants";

const INITIAL: TeamState = { status: "idle" };

/**
 * One person on the roster, with a switch for each role.
 *
 * Two separate forms rather than one with two buttons, because each toggle
 * sends a DIFFERENT pair of values — its role and the opposite of what the row
 * currently shows — and a submit button can only contribute one name and
 * value. Both are fixed at render, so each button's label and effect are
 * decided by the data rather than worked out on tap.
 *
 * Each form reports beneath itself, which is why there are two hooks: a roster
 * of ten people cannot carry one shared message and still say which switch it
 * came from. That is LinkRow's reasoning, applied to a different pair.
 *
 * Removing somebody's LAST role takes them off this list, because
 * list_managers() returns people who hold one. The row then unmounts and its
 * message goes with it — the roster being shorter is the confirmation.
 */
export function TeamRow({
  member,
  isYou,
}: {
  member: TeamMember;
  /**
   * True when this is the signed-in admin's own row, matched on the address.
   * list_managers() returns no ids by design, so the only row the page can
   * identify is the one belonging to the person reading it — which is the row
   * that matters, because removing your own admin is the dangerous button
   * here.
   */
  isYou: boolean;
}) {
  return (
    <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
      <div className="flex items-baseline justify-between gap-3">
        {/* A JSX text child, which React escapes. display_name is checked for
            length by 0001 and for nothing else. */}
        <p className="min-w-0 flex-1 truncate text-[15px] font-extrabold">
          {member.display_name}
        </p>
        {isYou ? (
          <span className="shrink-0 rounded-full bg-accent-fill px-2 py-0.5 text-[10px] font-extrabold uppercase tracking-[0.4px] text-on-accent">
            You
          </span>
        ) : null}
      </div>

      <p className="mt-0.5 truncate text-[13px] text-muted">{member.email}</p>

      <RoleToggle
        email={member.email}
        role="manager"
        on={member.is_manager}
        onLabel="Manager"
        offLabel="Not a manager"
        turnOn="Make manager"
        turnOff="Remove manager"
      />

      <RoleToggle
        email={member.email}
        role="admin"
        on={member.is_admin}
        onLabel="Admin"
        offLabel="Not an admin"
        turnOn="Make admin"
        turnOff="Remove admin"
        warn={isYou && member.is_admin}
      />
    </div>
  );
}

function RoleToggle({
  email,
  role,
  on,
  onLabel,
  offLabel,
  turnOn,
  turnOff,
  warn = false,
}: {
  email: string;
  role: TeamRole;
  on: boolean;
  onLabel: string;
  offLabel: string;
  turnOn: string;
  turnOff: string;
  /** Set for removing your own admin role: the one irreversible-ish tap here. */
  warn?: boolean;
}) {
  const [state, formAction, pending] = useActionState(changeRole, INITIAL);

  return (
    <div className="mt-3 border-t border-border pt-3">
      <form action={formAction} className="flex items-center gap-3">
        <input type="hidden" name={TEAM_FIELDS.email} value={email} />
        <input type="hidden" name={TEAM_FIELDS.role} value={role} />
        {/* The opposite of what the row shows, decided at render. */}
        <input type="hidden" name={TEAM_FIELDS.enabled} value={on ? "0" : "1"} />

        <span className="min-w-0 flex-1 text-[13px] font-bold">
          {on ? onLabel : offLabel}
        </span>

        <button
          type="submit"
          disabled={pending}
          className="h-11 shrink-0 rounded-full bg-surface-2 px-4 text-[13px] font-bold text-text transition-colors hover:bg-surface-3 disabled:opacity-60"
        >
          {pending ? "Working…" : on ? turnOff : turnOn}
        </button>
      </form>

      {warn ? (
        <p className="mt-1.5 text-[12px] leading-[1.4] text-muted">
          This is your own admin role. You can take it off while somebody else
          holds one.
        </p>
      ) : null}

      {state.status === "saved" ? (
        <p role="status" className="mt-1.5 text-[12px] leading-[1.4] text-muted">
          {state.message}
        </p>
      ) : null}

      {state.status === "error" ? (
        <div
          role="alert"
          className="mt-2 rounded-input border border-danger px-3 py-2"
        >
          <p className="text-[12px] font-bold text-danger">{state.title}</p>
          <p className="mt-0.5 text-[12px] leading-[1.4] text-danger">
            {state.message}
          </p>
        </div>
      ) : null}
    </div>
  );
}
