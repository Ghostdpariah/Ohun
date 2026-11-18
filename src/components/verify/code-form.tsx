"use client";

import Link from "next/link";
import { useActionState, useState } from "react";
import {
  verifyCode,
  type VerifyFormState,
} from "@/app/(shell)/profile/verify/actions";
import { Input } from "@/components/ui/input";
import {
  CODE_LENGTH,
  VERIFY_FIELDS,
  VERIFY_PATH,
} from "@/lib/verification/constants";

const IDLE: VerifyFormState = { status: "idle" };

/**
 * Step 2: the six digits.
 *
 * "Send a new code" and "Use a different email" are one link, because both need the
 * address typed again: the database keeps only a hash and a mask of it, so there is nothing
 * to send a second code to. The start screen says so.
 */
export function CodeForm() {
  const [state, formAction, pending] = useActionState(verifyCode, IDLE);
  const [code, setCode] = useState("");

  const failed = state.status === "error";
  const digits = code.replace(/\D/g, "");

  return (
    <form action={formAction} className="mt-6">
      <label htmlFor="verify-code" className="block text-[15px] font-bold">
        {CODE_LENGTH}-digit code
      </label>

      <Input
        id="verify-code"
        name={VERIFY_FIELDS.code}
        type="text"
        inputMode="numeric"
        autoComplete="one-time-code"
        pattern="[0-9]*"
        maxLength={CODE_LENGTH + 2}
        spellCheck={false}
        placeholder="000000"
        value={code}
        onChange={(event) => setCode(event.target.value)}
        readOnly={pending}
        aria-invalid={failed && state.field === "code" ? true : undefined}
        className="mt-2 text-center text-[22px] font-extrabold tracking-[6px]"
      />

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
        disabled={pending || digits.length !== CODE_LENGTH}
        className="mt-5 h-[var(--h-button-lg)] w-full rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent transition-opacity disabled:opacity-50"
      >
        {pending ? "Checking…" : "Verify"}
      </button>

      <Link
        href={`${VERIFY_PATH}?new=1`}
        className="mt-3 flex min-h-11 items-center justify-center text-[14px] font-bold text-accent-text"
      >
        Send a new code or use a different email
      </Link>
    </form>
  );
}
