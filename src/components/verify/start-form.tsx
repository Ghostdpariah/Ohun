"use client";

import { useActionState, useState } from "react";
import {
  requestCode,
  type VerifyFormState,
} from "@/app/(shell)/profile/verify/actions";
import { Input } from "@/components/ui/input";
import { STUDENT_EMAIL_LABEL, VERIFY_FIELDS } from "@/lib/verification/constants";

const IDLE: VerifyFormState = { status: "idle" };

/**
 * Step 1: the student email, and "Send code".
 *
 * The box is controlled so a refusal keeps what was typed. It never remembers the
 * address anywhere else: not in storage, not in the URL. A successful request redirects to
 * the code screen, which knows the address only as a mask.
 */
export function StartForm() {
  const [state, formAction, pending] = useActionState(requestCode, IDLE);
  const [email, setEmail] = useState("");

  const failed = state.status === "error";

  return (
    <form action={formAction} className="mt-6">
      <label htmlFor="student-email" className="block text-[15px] font-bold">
        {STUDENT_EMAIL_LABEL}
      </label>

      <Input
        id="student-email"
        name={VERIFY_FIELDS.email}
        type="email"
        inputMode="email"
        autoComplete="email"
        autoCapitalize="none"
        autoCorrect="off"
        spellCheck={false}
        placeholder="name@student.oauife.edu.ng"
        value={email}
        onChange={(event) => setEmail(event.target.value)}
        readOnly={pending}
        aria-invalid={failed && state.field === "email" ? true : undefined}
        aria-describedby="student-email-hint"
        className="mt-2"
      />

      <p
        id="student-email-hint"
        className="mt-2 text-[13px] leading-[1.45] text-muted"
      >
        We send a 6-digit code to it. One student email can verify one account.
      </p>

      {failed ? (
        <div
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
        disabled={pending || email.trim() === ""}
        className="mt-5 h-[var(--h-button-lg)] w-full rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent transition-opacity disabled:opacity-50"
      >
        {pending ? "Sending…" : "Send code"}
      </button>
    </form>
  );
}
