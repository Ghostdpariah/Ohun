"use client";

import { useActionState } from "react";
import { changeRole, type TeamState } from "@/app/admin/team/actions";
import { Input } from "@/components/ui/input";
import { TEAM_FIELDS } from "@/lib/artists/constants";

const INITIAL: TeamState = { status: "idle" };

/**
 * Add somebody to the team by their address.
 *
 * Two buttons, one field. They share the action every row control uses and
 * differ only in the role they send, and they send it in "add" mode: adding only
 * ever RAISES somebody. Typing an admin's address and pressing "Add as manager"
 * therefore says they are already an admin and changes nothing, where a row's
 * control would have made them a manager.
 *
 * The address is how the pair is keyed, because set_manager() and set_admin()
 * take one and no function in 0024 returns a person's id. It has to be the
 * address they signed in with, which is why the hint says so: an admin typing
 * a guess gets no_such_member rather than a silent nothing.
 */
export function AddTeammateForm() {
  const [state, formAction, pending] = useActionState(changeRole, INITIAL);

  return (
    <div className="mt-2 rounded-[20px] bg-surface-1 p-4">
      <h2 className="text-lg font-extrabold">Add somebody</h2>
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        The address they signed in with. They have to have joined already —
        a role cannot be held by somebody with no account.
      </p>

      <form action={formAction} className="mt-3">
        <input type="hidden" name={TEAM_FIELDS.mode} value="add" />

        <label htmlFor={TEAM_FIELDS.email} className="sr-only">
          Email address
        </label>
        <Input
          id={TEAM_FIELDS.email}
          name={TEAM_FIELDS.email}
          type="email"
          inputMode="email"
          placeholder="name@example.edu"
          maxLength={254}
          autoComplete="off"
          aria-invalid={state.status === "error" || undefined}
          className="text-[15px]"
        />

        <div className="mt-3 flex gap-2">
          <button
            type="submit"
            name={TEAM_FIELDS.role}
            value="manager"
            disabled={pending}
            className="h-11 flex-1 rounded-full bg-accent-fill text-sm font-extrabold text-on-accent transition-opacity disabled:opacity-60"
          >
            {pending ? "Working…" : "Add as manager"}
          </button>

          <button
            type="submit"
            name={TEAM_FIELDS.role}
            value="admin"
            disabled={pending}
            className="h-11 shrink-0 rounded-full bg-surface-2 px-4 text-sm font-bold text-text transition-colors hover:bg-surface-3 disabled:opacity-60"
          >
            Add as admin
          </button>
        </div>
      </form>

      {state.status === "saved" ? (
        <p role="status" className="mt-2.5 text-[13px] leading-[1.45] text-muted">
          {state.message}
        </p>
      ) : null}

      {state.status === "error" ? (
        <div
          role="alert"
          className="mt-2.5 rounded-input border border-danger px-3 py-2.5"
        >
          <p className="text-[13px] font-bold text-danger">{state.title}</p>
          <p className="mt-0.5 text-[13px] leading-[1.45] text-danger">
            {state.message}
          </p>
        </div>
      ) : null}
    </div>
  );
}
