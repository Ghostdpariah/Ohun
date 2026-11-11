import Link from "next/link";
import { REFERRAL_ERRORS, type ReferralErrorKey } from "@/lib/referrals/messages";

/**
 * The join page when there is nothing to join: full, closed, invalid, or the
 * visitor has burned through the per-IP miss allowance.
 *
 * One component for all four on purpose. The copy differs — it comes from the
 * shared map — but the shape does not: a message and a Sign in link, and
 * nothing a visitor can act on to learn more. 'full' and 'closed' never say
 * which ceiling is binding, and 'invalid' never confirms whether a slug exists.
 *
 * There is no form here and no retry button. A link that is full stays full,
 * and a retry control would only invite someone to hammer it.
 */
export function JoinUnavailable({ errorKey }: { errorKey: ReferralErrorKey }) {
  const copy = REFERRAL_ERRORS[errorKey];

  return (
    <div className="mt-8 rounded-[20px] bg-surface-1 p-6">
      <h1 className="text-[26px] font-extrabold leading-[1.15] tracking-[-0.6px]">
        {copy.title}
      </h1>
      <p className="mt-2.5 text-[15px] leading-[1.5] text-muted">{copy.body}</p>

      <Link
        href="/signup"
        className="mt-5 inline-flex h-[var(--h-button)] items-center justify-center rounded-full bg-surface-2 px-5 text-sm font-bold text-text transition-colors hover:bg-surface-3"
      >
        Sign in
      </Link>
    </div>
  );
}
