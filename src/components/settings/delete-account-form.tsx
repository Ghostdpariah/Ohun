"use client";

import { useActionState, useState } from "react";
import {
  deleteAccount,
  type DeleteAccountState,
} from "@/app/settings/delete-account/actions";
import { DELETE_CONFIRM_WORD, DELETE_FIELDS } from "@/lib/account/constants";

const INITIAL: DeleteAccountState = { status: "idle" };

/**
 * The typed confirmation and the one button that deletes the account.
 *
 * The button stays off until the word matches, which is a convenience: the action
 * checks the same word and so does the database (0036), so nothing here is the lock.
 * The word is compared after trimming, as the other two are. The text is kept in state
 * so a refusal does not clear it and make somebody type it again.
 *
 * It can take a few seconds for an artist (their files are removed one folder at a
 * time), so the button says what it is doing and the page says not to close it.
 */
export function DeleteAccountForm() {
  const [state, formAction, pending] = useActionState(deleteAccount, INITIAL);
  const [typed, setTyped] = useState("");

  const ready = typed.trim() === DELETE_CONFIRM_WORD;

  return (
    <form action={formAction} className="mt-6">
      <label htmlFor="delete-confirm" className="block text-[15px] font-bold">
        Type {DELETE_CONFIRM_WORD} to confirm
      </label>

      <input
        id="delete-confirm"
        name={DELETE_FIELDS.confirm}
        type="text"
        value={typed}
        onChange={(event) => setTyped(event.target.value)}
        autoComplete="off"
        autoCapitalize="characters"
        autoCorrect="off"
        spellCheck={false}
        readOnly={pending}
        aria-describedby={state.status === "error" ? "delete-error" : undefined}
        className="mt-2 h-12 w-full rounded-input border-2 border-border bg-surface-1 px-4 text-[16px] font-bold tracking-[1px] text-text outline-none focus:border-danger"
      />

      {state.status === "error" ? (
        <div
          id="delete-error"
          role="alert"
          className="mt-3 rounded-input border border-danger px-3 py-3"
        >
          <p className="text-[13px] font-bold text-danger">{state.title}</p>
          <p className="mt-1 text-[13px] leading-[1.45] text-danger">
            {state.message}
          </p>
        </div>
      ) : null}

      <button
        type="submit"
        disabled={!ready || pending}
        className="mt-4 h-[var(--h-button-lg)] w-full rounded-full bg-danger text-[15px] font-extrabold text-bg transition-opacity disabled:opacity-50"
      >
        {pending ? "Deleting…" : "Delete my account"}
      </button>

      {pending ? (
        <p
          role="status"
          className="mt-3 text-[13px] leading-[1.45] text-muted"
        >
          This can take a few seconds if you have uploaded music. Please do not
          close this page.
        </p>
      ) : null}
    </form>
  );
}
