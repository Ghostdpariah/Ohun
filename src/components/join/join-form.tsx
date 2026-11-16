"use client";

import Link from "next/link";
import { useActionState, useState } from "react";
import { requestJoinLink, type JoinState } from "@/app/join/[slug]/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { CaptchaField } from "@/components/captcha/captcha-field";
import { captchaRequired } from "@/lib/captcha/constants";
import { JOIN_FIELDS } from "@/lib/referrals/constants";

const INITIAL: JoinState = { status: "idle" };

/**
 * The join form: an email and two required consent boxes.
 *
 * Both boxes are `required`, so the browser blocks an empty submit, and the
 * action checks them again because a browser is not a validator. Neither is
 * the end of it: redeem_referral() refuses unless both arrive true, because
 * everything between here and there travels through auth metadata that anyone
 * with the public anon key can write.
 *
 * `termsVersion` is rendered into a hidden field rather than looked up at
 * submit time. It is the version the person is actually being shown, which is
 * the only version their consent can honestly be recorded against — if an
 * admin publishes new text while this page is open, the action refuses and the
 * page re-renders with the new version rather than silently accepting against
 * text that is no longer published.
 */
export function JoinForm({
  slug,
  termsVersion,
  inviterLabel,
}: {
  slug: string;
  termsVersion: string;
  /** Null for a member link, where the inviter is never named. */
  inviterLabel: string | null;
}) {
  const [state, formAction, pending] = useActionState(
    requestJoinLink,
    INITIAL,
  );

  // The security check: the button stays off until it has a token (see
  // CaptchaField), so a form is never sent while the check is still loading.
  const [captchaReady, setCaptchaReady] = useState(!captchaRequired());

  const error = state.status === "error" ? state : null;
  const sent = state.status === "sent" ? state : null;

  return (
    <div className="mt-4">
      {error ? (
        <div
          role="alert"
          className="mb-5 rounded-input border border-danger px-4 py-3"
        >
          {error.title ? (
            <p className="text-sm font-bold text-danger">{error.title}</p>
          ) : null}
          <p className="text-[13px] leading-[1.45] text-danger">
            {error.message}
          </p>
          {error.staleVersion ? (
            <p className="mt-2 text-[13px] leading-[1.45] text-danger">
              Reload the page to see the current version, then tick the boxes
              again.
            </p>
          ) : null}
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

      <form action={formAction} noValidate>
        <input type="hidden" name={JOIN_FIELDS.slug} value={slug} />
        <input
          type="hidden"
          name={JOIN_FIELDS.termsVersion}
          value={termsVersion}
        />

        <Label htmlFor="join-email">Email</Label>
        <Input
          id="join-email"
          name={JOIN_FIELDS.email}
          type="email"
          placeholder="you@email.com"
          autoComplete="email"
          inputMode="email"
          aria-invalid={error?.field === "email" || undefined}
          aria-describedby={
            error?.field === "email" ? "join-email-error" : undefined
          }
          className="font-medium"
          required
        />
        {error?.field === "email" ? (
          <p id="join-email-error" className="mt-1.5 text-[13px] text-danger">
            {error.message}
          </p>
        ) : null}

        <fieldset
          className="mt-4"
          aria-invalid={error?.field === "consent" || undefined}
        >
          <legend className="sr-only">Confirmations</legend>

          <label className="flex items-start gap-3 py-2">
            <input
              type="checkbox"
              name={JOIN_FIELDS.ageConfirmed}
              value="1"
              required
              className="mt-0.5 size-7 shrink-0 rounded-lg accent-accent-fill"
            />
            <span className="text-sm leading-[1.5]">I am 18 or older.</span>
          </label>

          <label className="flex items-start gap-3 py-2">
            <input
              type="checkbox"
              name={JOIN_FIELDS.termsAccepted}
              value="1"
              required
              className="mt-0.5 size-7 shrink-0 rounded-lg accent-accent-fill"
            />
            <span className="text-sm leading-[1.5]">
              I agree to the{" "}
              <Link
                href="/terms"
                className="font-bold text-accent-text underline"
              >
                Terms
              </Link>{" "}
              and{" "}
              <Link
                href="/privacy"
                className="font-bold text-accent-text underline"
              >
                Privacy Policy
              </Link>
              .
            </span>
          </label>
        </fieldset>

        {/*
          Counts only, never names. The wording changes with the kind of link:
          an artist or campaign link can say whose it is, a member link cannot.
        */}
        <p className="mt-3.5 text-xs leading-[1.5] text-muted">
          {inviterLabel
            ? `${inviterLabel} will see how many people joined through their link, never who.`
            : "They will only ever see how many people joined through their link, never who."}
        </p>

        <CaptchaField resetKey={state} onReadyChange={setCaptchaReady} />

        <Button
          type="submit"
          size="lg"
          disabled={pending || !captchaReady}
          className="mt-4 w-full"
        >
          {pending ? "Sending…" : "Send my sign-in link"}
        </Button>
      </form>

      <p className="mt-4 text-center text-sm text-muted">
        Already a member?{" "}
        <Link href="/signup" className="font-bold text-accent-text underline">
          Sign in
        </Link>
      </p>
    </div>
  );
}
