"use client";

import { useActionState } from "react";
import { requestSignInLink, type SignupState } from "@/app/signup/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { SIGNUP_ERRORS, isSignupErrorKey } from "@/lib/auth-messages";

const INITIAL: SignupState = { status: "idle" };

export function SignupForm({ initialError }: { initialError?: string }) {
  const [state, formAction, pending] = useActionState(
    requestSignInLink,
    INITIAL,
  );

  const banner =
    state.status === "error"
      ? { title: state.title, message: state.message }
      : initialError && isSignupErrorKey(initialError)
        ? {
            title: SIGNUP_ERRORS[initialError].title,
            message: SIGNUP_ERRORS[initialError].body,
          }
        : null;

  const fieldError = state.status === "error" ? state.field : undefined;
  const sent = state.status === "sent";

  return (
    <div className="mt-7">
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
        <div
          role="status"
          className="mb-5 rounded-input bg-surface-1 px-4 py-3"
        >
          <p className="text-sm font-bold">Check your inbox</p>
          <p className="mt-1 text-[13px] leading-[1.45] text-muted">
            We sent a sign-in link to {state.email}. It expires in an hour and
            works once.
          </p>
        </div>
      ) : null}

      <form action={formAction} noValidate>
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
            aria-describedby={fieldError === "code" ? "code-error" : undefined}
            className="font-bold uppercase tracking-[1px]"
            required
          />
          {fieldError === "code" ? (
            <p id="code-error" className="mt-1.5 text-[13px] text-danger">
              {state.status === "error" ? state.message : null}
            </p>
          ) : null}
        </div>

        <div className="mt-4">
          <Label htmlFor="email">Email</Label>
          <Input
            id="email"
            name="email"
            type="email"
            placeholder="you@email.com"
            autoComplete="email"
            inputMode="email"
            aria-invalid={fieldError === "email" || undefined}
            aria-describedby={fieldError === "email" ? "email-error" : undefined}
            className="font-medium"
            required
          />
          {fieldError === "email" ? (
            <p id="email-error" className="mt-1.5 text-[13px] text-danger">
              {state.status === "error" ? state.message : null}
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
