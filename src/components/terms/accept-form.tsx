"use client";

import Link from "next/link";
import { useActionState } from "react";
import { recordConsent, type AcceptState } from "@/app/accept-terms/actions";
import { Button } from "@/components/ui/button";
import { JOIN_FIELDS } from "@/lib/referrals/constants";

const INITIAL: AcceptState = { status: "idle" };

/**
 * The consent interstitial's form. The same two boxes as /join/[slug], for the
 * same reason and recorded against the same version.
 *
 * It reuses JOIN_FIELDS rather than defining its own names: both forms feed
 * functions that take the same three values, and two sets of field names for
 * one shape is how the two drift.
 *
 * `termsVersion` is a hidden field carrying the version the person is actually
 * being shown, not one looked up at submit time. That is the only version
 * their consent can honestly be recorded against — and if an admin publishes
 * new text while this page is open, the action refuses and the page re-renders
 * against the wording now in force.
 */
export function AcceptForm({
  termsVersion,
  next,
  isNewToTerms,
}: {
  termsVersion: string;
  /** Where to go once consent is recorded. Normalised by safeNext server-side. */
  next: string;
  /**
   * True when nobody has ever asked this member — an invite-code member with
   * no consent record. False when they agreed before and the text has since
   * changed, which needs different words.
   */
  isNewToTerms: boolean;
}) {
  const [state, formAction, pending] = useActionState(recordConsent, INITIAL);

  const error = state.status === "error" ? state : null;

  return (
    <div className="mt-6">
      <h1 className="text-[26px] font-extrabold leading-[1.15] tracking-[-0.6px]">
        {isNewToTerms ? "One thing before you carry on" : "Our terms have changed"}
      </h1>
      <p className="mt-2.5 text-[15px] leading-[1.5] text-muted">
        {isNewToTerms
          ? "We never asked you to agree to these, and we should have. Have a read and tick both boxes."
          : "We have published new wording. Have a read and agree again — we only ever record consent against the text you were actually shown."}
      </p>

      {error ? (
        <div
          role="alert"
          className="mt-5 rounded-input border border-danger px-4 py-3"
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

      <form action={formAction} noValidate className="mt-5">
        <input
          type="hidden"
          name={JOIN_FIELDS.termsVersion}
          value={termsVersion}
        />
        <input type="hidden" name="next" value={next} />

        <fieldset aria-invalid={error?.field === "consent" || undefined}>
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

        <Button type="submit" size="lg" disabled={pending} className="mt-5 w-full">
          {pending ? "Saving…" : "Agree and carry on"}
        </Button>
      </form>

      {/*
        No "not now". There is nothing behind this screen until consent is
        recorded — the proxy sends every other route back here — so a dismiss
        control would be a button that does nothing. Signing out is the honest
        way out, and it is the only other thing offered.

        reason=terms so the sign-out route does not greet a member with "you
        need an invite", which is the banner it shows by default and which is
        true for the case it was written for, not for this one.

        A PLAIN <a>, NOT <Link>, AND THAT IS LOAD-BEARING. /auth/sign-out is a
        GET that signs the person out. A production build prefetches every
        <Link> that scrolls into view, a prefetch is a real GET to the route
        handler, and so this page signed the member out about a second after it
        rendered: the form's POST then had no session, the proxy redirected it
        to /signup, and the client showed "An unexpected response was received
        from the server" with consent unsaved. `next dev` never prefetches, which
        is why it only ever failed on the deployed site. An <a> is not prefetched.
        (The route also refuses prefetch requests now, as a second lock.)
      */}
      {/* eslint-disable-next-line @next/next/no-html-link-for-pages */}
      <a
        href="/auth/sign-out?reason=terms"
        className="mt-3 flex h-11 w-full items-center justify-center text-sm font-bold text-muted underline-offset-2 hover:underline"
      >
        Sign out instead
      </a>
    </div>
  );
}
