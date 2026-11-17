"use client";

import { useActionState, useState } from "react";
import {
  changeNotifications,
  changeRole,
  type TeamState,
} from "@/app/admin/team/actions";
import {
  TEAM_FIELDS,
  TEAM_ROLES,
  TEAM_ROLE_BLURBS,
  TEAM_ROLE_LABELS,
  roleOf,
  type TeamMember,
  type TeamRole,
} from "@/lib/artists/constants";

const INITIAL: TeamState = { status: "idle" };

/**
 * One person on the roster, with ONE role control: Member, Manager or Admin.
 *
 * It replaced two independent switches. Those mirrored two database flags, and
 * an admin is a manager whether or not the manager flag is set, so a row read
 * "Not a manager" beside "Admin" and both were true. A person has one role; the
 * action turns the choice into the two functions the database has.
 *
 * ---- the guards, and where each one lives -----------------------------------
 *
 *   last admin      set_admin() refuses a change that would leave no admin at all
 *                   (P0044), whatever this shows. The note under the roster says
 *                   when it applies, and the refusal reads in the row.
 *   your own admin  a note under your own row, as before: you can take it off
 *                   while somebody else holds one.
 *   leaving admin   needs a SECOND tap. Choosing Member or Manager on an admin
 *                   opens a confirmation that says who becomes what, and nothing
 *                   is sent until Confirm. (There was no confirmation before;
 *                   only the note. Raising somebody, and every other change, is
 *                   one tap.)
 *
 * Choosing Member takes the person off this list, because list_managers()
 * returns people who hold a role. They stay a member of Ohun; the roster being
 * shorter is the confirmation, as it was when the last role was switched off.
 *
 * ---- the notification switch (0035) ------------------------------------------
 *
 * A second, separate form: whether this person gets an email when an artist applies
 * or something is reported. It sends the state it should END UP in, so a double tap
 * cannot flip it back. It is drawn only when the roster carries the column, so the
 * page still works against a database that has not had 0035 applied. Only an admin
 * reaches this screen; the function behind it is admin-only regardless.
 */
export function TeamRow({
  member,
  isYou,
}: {
  member: TeamMember;
  /**
   * True when this is the signed-in admin's own row, matched on the address.
   * list_managers() returns no ids by design, so the only row the page can
   * identify is the one belonging to the person reading it, which is the row
   * that matters, because removing your own admin is the dangerous tap here.
   */
  isYou: boolean;
}) {
  const [state, formAction, pending] = useActionState(changeRole, INITIAL);
  const [notifyState, notifyAction, notifyPending] = useActionState(
    changeNotifications,
    INITIAL,
  );

  /**
   * The role waiting for a confirmation, tied to the state it was asked in. When
   * the action answers, `state` is a new object and the confirmation goes with
   * it, with no effect and no reset to forget.
   */
  const [armed, setArmed] = useState<{
    role: TeamRole;
    since: TeamState;
  } | null>(null);

  const current = roleOf(member);
  const confirming = armed && armed.since === state ? armed.role : null;
  const ownAdmin = isYou && current === "admin";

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

      <form action={formAction} className="mt-3 border-t border-border pt-3">
        <input type="hidden" name={TEAM_FIELDS.email} value={member.email} />
        <input type="hidden" name={TEAM_FIELDS.mode} value="set" />

        {/* Three submit buttons, one per role: each sends the role it names, so
            a tap is the whole request. Radios by role, not by type, so a screen
            reader hears one choice of three and which is held. */}
        <div
          role="radiogroup"
          aria-label={`Role for ${member.display_name}`}
          className="flex gap-1 rounded-full bg-surface-2 p-1"
        >
          {TEAM_ROLES.map((role) => (
            <button
              key={role}
              type="submit"
              role="radio"
              aria-checked={role === current}
              name={TEAM_FIELDS.role}
              value={role}
              disabled={pending}
              onClick={(event) => {
                // The role already held: nothing to send.
                if (role === current) {
                  event.preventDefault();
                  return;
                }

                // Leaving admin is the one change that asks twice.
                if (current === "admin") {
                  event.preventDefault();
                  setArmed({ role, since: state });
                }
              }}
              className={[
                "h-11 flex-1 rounded-full text-[13px] transition-colors disabled:opacity-60",
                role === current
                  ? "bg-accent-fill font-extrabold text-on-accent"
                  : "font-bold text-text",
              ].join(" ")}
            >
              {TEAM_ROLE_LABELS[role]}
            </button>
          ))}
        </div>

        <p className="mt-2 text-[12px] leading-[1.4] text-muted">
          {TEAM_ROLE_BLURBS[current]}
        </p>

        {ownAdmin ? (
          <p className="mt-1.5 text-[12px] leading-[1.4] text-muted">
            This is your own admin role. You can take it off while somebody else
            holds one.
          </p>
        ) : null}

        {confirming ? (
          <div
            role="alertdialog"
            aria-label="Confirm removing the admin role"
            className="mt-3 rounded-input border border-danger px-3 py-3"
          >
            <p className="text-[13px] font-bold leading-[1.45]">
              {ownAdmin
                ? `Take your own admin role off? You become a ${TEAM_ROLE_LABELS[confirming].toLowerCase()}, you lose this screen, and only another admin can give it back.`
                : `Remove ${member.display_name}’s admin role? They become a ${TEAM_ROLE_LABELS[confirming].toLowerCase()}.`}
            </p>

            <div className="mt-2.5 flex gap-2">
              <button
                type="submit"
                name={TEAM_FIELDS.role}
                value={confirming}
                disabled={pending}
                className="h-11 flex-1 rounded-full bg-danger text-[13px] font-extrabold text-bg transition-opacity disabled:opacity-60"
              >
                {pending ? "Working…" : "Remove admin role"}
              </button>
              <button
                type="button"
                onClick={() => setArmed(null)}
                disabled={pending}
                className="h-11 shrink-0 rounded-full border-2 border-border bg-bg px-4 text-[13px] font-bold text-text disabled:opacity-60"
              >
                Cancel
              </button>
            </div>
          </div>
        ) : null}
      </form>

      {member.notifications !== undefined ? (
        <form
          action={notifyAction}
          className="mt-3 flex items-center gap-3 border-t border-border pt-3"
        >
          <input type="hidden" name={TEAM_FIELDS.email} value={member.email} />
          {/* The state the switch should END UP in. */}
          <input
            type="hidden"
            name={TEAM_FIELDS.notifications}
            value={member.notifications ? "off" : "on"}
          />

          <div className="min-w-0 flex-1">
            <p className="text-[13px] font-bold">Emails about new work</p>
            <p className="mt-0.5 text-[12px] leading-[1.4] text-muted">
              When an artist applies or something is reported.
            </p>
          </div>

          <button
            type="submit"
            role="switch"
            aria-checked={member.notifications}
            aria-label={`Application and report emails for ${member.display_name}`}
            disabled={notifyPending}
            className="flex h-11 w-[60px] shrink-0 items-center justify-center disabled:opacity-60"
          >
            <span
              aria-hidden="true"
              className={[
                "relative h-7 w-12 rounded-full transition-colors",
                member.notifications ? "bg-accent-fill" : "bg-surface-3",
              ].join(" ")}
            >
              <span
                className={[
                  "absolute top-1 size-5 rounded-full transition-all",
                  member.notifications
                    ? "left-6 bg-on-accent"
                    : "left-1 bg-muted",
                ].join(" ")}
              />
            </span>
          </button>
        </form>
      ) : null}

      {notifyState.status === "saved" ? (
        <p role="status" className="mt-1.5 text-[12px] leading-[1.4] text-muted">
          {notifyState.message}
        </p>
      ) : null}

      {notifyState.status === "error" ? (
        <div
          role="alert"
          className="mt-2 rounded-input border border-danger px-3 py-2"
        >
          <p className="text-[12px] font-bold text-danger">
            {notifyState.title}
          </p>
          <p className="mt-0.5 text-[12px] leading-[1.4] text-danger">
            {notifyState.message}
          </p>
        </div>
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
