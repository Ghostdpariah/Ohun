"use client";

import { useActionState, useState } from "react";
import { ChevronDown } from "lucide-react";
import {
  requestSignInLink,
  type SignupMode,
  type SignupState,
} from "@/app/signup/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { cn } from "@/lib/utils";
import { CaptchaField } from "@/components/captcha/captcha-field";
import { SIGNUP_ERRORS, isSignupErrorKey } from "@/lib/auth-messages";
import { captchaRequired } from "@/lib/captcha/constants";

const INITIAL: SignupState = { status: "idle" };

/**
 * /signup without a referral slug.
 *
 * Signing in is the whole of the primary path now. An invite code is the admin
 * fallback — codes are not issued to members any more, and most people arriving
 * here either have an account or need somebody's link — so the code field sits
 * behind a disclosure rather than a tab given equal weight to signing in.
 *
 * The disclosure IS the mode: open means `join` and the code is required,
 * closed means `signin` and no code is sent. One form and one action, because
 * two of each would mean two ways for the same failure to render.
 */
export function SignupForm({ initialError }: { initialError?: string }) {
  const [state, formAction, pending] = useActionState(
    requestSignInLink,
    INITIAL,
  );

  // The security check. The button stays off until it has produced a token (or
  // when none is needed), so nobody sends a form and reads an error for
  // something that was still loading.
  const [captchaReady, setCaptchaReady] = useState(!captchaRequired());

  const [showCode, setShowCode] = useState(false);
  const mode: SignupMode = showCode ? "join" : "signin";

  // The action result belongs to the mode that produced it; opening or closing
  // the disclosure should not leave a stale "check your inbox" behind.
  const [submittedMode, setSubmittedMode] = useState<SignupMode>("signin");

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
            {current?.status === "error" ? current.message : null}
          </p>
        ) : null}

        <div className="mt-4">
          <button
            type="button"
            aria-expanded={showCode}
            aria-controls="invite-code-panel"
            onClick={() => setShowCode((open) => !open)}
            className="flex h-11 w-full items-center gap-1.5 text-left text-sm font-bold text-accent-text"
          >
            <ChevronDown
              aria-hidden="true"
              size={18}
              strokeWidth={2.5}
              className={cn(
                "transition-transform",
                showCode ? "rotate-0" : "-rotate-90",
              )}
            />
            I have an invite code
          </button>

          {/*
            Rendered only when open, so an empty code field cannot be submitted
            by a browser that autofills hidden inputs — and so `required` below
            never blocks a plain sign-in.
          */}
          {showCode ? (
            <div id="invite-code-panel" className="mt-1">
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
        </div>

        <CaptchaField resetKey={state} onReadyChange={setCaptchaReady} />

        <Button
          type="submit"
          size="lg"
          disabled={pending || !captchaReady}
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
