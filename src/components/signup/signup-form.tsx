"use client";

import { useActionState, useState } from "react";
import {
  requestSignInLink,
  type SignupMode,
  type SignupState,
} from "@/app/signup/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { cn } from "@/lib/utils";
import { SIGNUP_ERRORS, isSignupErrorKey } from "@/lib/auth-messages";

const INITIAL: SignupState = { status: "idle" };

const MODES: { value: SignupMode; label: string }[] = [
  { value: "join", label: "Join with a code" },
  { value: "signin", label: "Sign in" },
];

export function SignupForm({ initialError }: { initialError?: string }) {
  const [state, formAction, pending] = useActionState(
    requestSignInLink,
    INITIAL,
  );

  const [mode, setMode] = useState<SignupMode>("join");
  // The action result belongs to the mode that produced it; switching tabs
  // should not leave a stale "check your inbox" behind.
  const [submittedMode, setSubmittedMode] = useState<SignupMode>("join");

  const current =
    state.status !== "idle" && state.mode === mode && submittedMode === mode
      ? state
      : null;

  const banner =
    current?.status === "error"
      ? { title: current.title, message: current.message }
      : initialError && isSignupErrorKey(initialError)
        ? {
            title: SIGNUP_ERRORS[initialError].title,
            message: SIGNUP_ERRORS[initialError].body,
          }
        : null;

  const fieldError = current?.status === "error" ? current.field : undefined;
  const sent = current?.status === "sent" ? current : null;

  return (
    <div className="mt-7">
      <div
        role="radiogroup"
        aria-label="Join or sign in"
        className="mb-5 flex gap-1 rounded-[26px] bg-surface-2 p-1"
      >
        {MODES.map(({ value, label }) => {
          const selected = mode === value;
          return (
            <button
              key={value}
              type="button"
              role="radio"
              aria-checked={selected}
              onClick={() => setMode(value)}
              className={cn(
                "h-[var(--h-button)] flex-1 rounded-[22px] text-sm transition-colors",
                selected
                  ? "bg-accent-fill font-extrabold text-on-accent"
                  : "bg-transparent font-bold text-text hover:bg-surface-3",
              )}
            >
              {label}
            </button>
          );
        })}
      </div>

      {banner ? (
        <div
          role="alert"
          className="mb-5 rounded-input border border-danger px-4 py-3"
        >
          {banner.title ? (
            <p className="text-sm font-bold text-danger">{banner.title}</p>
          ) : null}
          <p className="text-[13px] leading-[1.45] text-danger">
            {banner.message}
          </p>
        </div>
      ) : null}

      {sent ? (
        <div role="status" className="mb-5 rounded-input bg-surface-1 px-4 py-3">
          <p className="text-sm font-bold">Check your inbox</p>
          <p className="mt-1 text-[13px] leading-[1.45] text-muted">
            We sent a sign-in link to {sent.email}. It expires in an hour and
            works once.
          </p>
        </div>
      ) : null}

      <form
        action={formAction}
        noValidate
        onSubmit={() => setSubmittedMode(mode)}
      >
        <input type="hidden" name="mode" value={mode} />

        {mode === "join" ? (
          <div>
            <Label htmlFor="code">Invite code</Label>
            <Input
              id="code"
              name="code"
              type="text"
              placeholder="e.g. OHUN-4F7K-2M9Q-X3T7"
              autoComplete="off"
              autoCapitalize="characters"
              spellCheck={false}
              inputMode="text"
              maxLength={19}
              aria-invalid={fieldError === "code" || undefined}
              aria-describedby={
                fieldError === "code" ? "code-error" : undefined
              }
              className="font-bold uppercase tracking-[1px]"
              required
            />
            {fieldError === "code" ? (
              <p id="code-error" className="mt-1.5 text-[13px] text-danger">
                {current?.status === "error" ? current.message : null}
              </p>
            ) : null}
          </div>
        ) : null}

        <div className={mode === "join" ? "mt-4" : undefined}>
          <Label htmlFor="email">Email</Label>
          <Input
            id="email"
            name="email"
            type="email"
            placeholder="you@email.com"
            autoComplete="email"
            inputMode="email"
            aria-invalid={fieldError === "email" || undefined}
            aria-describedby={
              fieldError === "email" ? "email-error" : undefined
            }
            className="font-medium"
            required
          />
          {fieldError === "email" ? (
            <p id="email-error" className="mt-1.5 text-[13px] text-danger">
              {current?.status === "error" ? current.message : null}
            </p>
          ) : null}
        </div>

        <Button
          type="submit"
          size="lg"
          disabled={pending}
          className="mt-5 w-full"
        >
          {pending ? "Sending…" : "Send my sign-in link"}
        </Button>
      </form>

      <p className="mt-3 text-center text-[13px] leading-[1.45] text-muted">
        We’ll email you a link. No password to remember.
      </p>
    </div>
  );
}
