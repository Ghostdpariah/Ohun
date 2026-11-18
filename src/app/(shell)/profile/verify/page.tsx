import type { Metadata } from "next";
import Link from "next/link";
import { ChevronLeft, ShieldCheck, Trophy, UserCheck } from "lucide-react";
import { Avatar } from "@/components/avatar";
import { CodeForm } from "@/components/verify/code-form";
import { OauBadge } from "@/components/verify/oau-badge";
import { StartForm } from "@/components/verify/start-form";
import { getMyProfileSummary } from "@/lib/profile/about";
import { getMyPhotos, primaryPhoto } from "@/lib/profile/photos";
import {
  CODE_LIFETIME_MINUTES,
  VERIFY_DONE_HEADLINE,
  VERIFY_EXPLANATION,
  VERIFY_HEADLINE,
} from "@/lib/verification/constants";
import { CODE_MESSAGES } from "@/lib/verification/messages";
import { getMyOauStatus } from "@/lib/verification/status";

export const metadata: Metadata = {
  title: VERIFY_HEADLINE,
};

/** The notes a terminal code failure can redirect with: compared, never printed. */
const NOTES = ["locked", "expired", "taken", "no_pending"] as const;
type Note = (typeof NOTES)[number];

function isNote(value: string | undefined): value is Note {
  return value !== undefined && (NOTES as readonly string[]).includes(value);
}

/**
 * /profile/verify: three screens in one route, chosen by my_oau_status() (0037).
 *
 *   verified                         done: the badge as it now appears
 *   a code is pending, not ?new=1    the code screen, with the address MASKED
 *   otherwise                        the start screen
 *
 * The page never knows the student email, only its mask. If the status cannot be read (a
 * database without 0037) it says verification is not available rather than showing a form
 * that cannot work.
 */
export default async function VerifyPage({
  searchParams,
}: {
  searchParams: Promise<{ new?: string; note?: string }>;
}) {
  const [{ new: fresh, note }, status] = await Promise.all([
    searchParams,
    getMyOauStatus(),
  ]);

  return (
    <div className="px-5 pb-6">
      <header className="flex h-16 items-center gap-2 pt-3">
        <Link
          href="/profile"
          aria-label="Back to profile"
          className="-ml-2.5 flex size-11 items-center justify-center rounded-full text-text"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2.2} />
        </Link>
        <h1 className="text-[22px] font-extrabold">
          {status.status === "ok" && status.verified
            ? "Your profile"
            : VERIFY_HEADLINE}
        </h1>
      </header>

      {status.status === "unavailable" ? (
        <p className="mt-4 text-[15px] leading-[1.5] text-muted">
          Verification is not available right now. Please try again later.
        </p>
      ) : status.verified ? (
        <Done />
      ) : status.pending && fresh !== "1" ? (
        <CodeScreen hint={status.emailHint} />
      ) : (
        <StartScreen
          note={isNote(note) ? note : null}
          waitSeconds={
            status.pending && status.resendAt
              ? Math.max(
                  0,
                  Math.ceil((Date.parse(status.resendAt) - Date.now()) / 1000),
                )
              : 0
          }
        />
      )}
    </div>
  );
}

function StartScreen({
  note,
  waitSeconds,
}: {
  note: Note | null;
  waitSeconds: number;
}) {
  const copy = note ? CODE_MESSAGES[note] : null;

  return (
    <>
      <p className="mt-1 text-[15px] font-bold leading-[1.4]">
        A badge and a better place in Matches
      </p>

      <p className="mt-2 text-[14px] leading-[1.5] text-muted">
        {VERIFY_EXPLANATION}
      </p>

      <ul className="mt-4 flex flex-col gap-3 text-[14px] leading-[1.45]">
        <Point icon={<UserCheck aria-hidden="true" size={20} strokeWidth={2} />}>
          A badge on your profile and match card
        </Point>
        <Point icon={<Trophy aria-hidden="true" size={20} strokeWidth={2} />}>
          Verified people rank higher in Matches
        </Point>
        <Point icon={<ShieldCheck aria-hidden="true" size={20} strokeWidth={2} />}>
          Nobody sees your student email, not even other students
        </Point>
      </ul>

      {copy ? (
        <div
          role="status"
          className="mt-5 rounded-input border border-border px-3 py-3"
        >
          <p className="text-[13px] font-bold">{copy.title}</p>
          <p className="mt-1 text-[13px] leading-[1.45] text-muted">{copy.body}</p>
        </div>
      ) : null}

      {waitSeconds > 0 ? (
        <p className="mt-5 text-[13px] leading-[1.45] text-muted">
          You asked for a code a moment ago. We do not keep your address, so type it
          again to get a new one. A new code can be sent in about {waitSeconds}{" "}
          seconds.
        </p>
      ) : null}

      <StartForm />
    </>
  );
}

function Point({
  icon,
  children,
}: {
  icon: React.ReactNode;
  children: React.ReactNode;
}) {
  return (
    <li className="flex items-center gap-3">
      <span className="shrink-0 text-accent-text">{icon}</span>
      <span>{children}</span>
    </li>
  );
}

function CodeScreen({ hint }: { hint: string | null }) {
  return (
    <>
      <p className="mt-1 text-[17px] font-extrabold">Check your student inbox</p>
      <p className="mt-2 text-[14px] leading-[1.5] text-muted">
        We sent a 6-digit code to{" "}
        <span className="font-bold text-text">{hint ?? "your student email"}</span>.
        It works for {CODE_LIFETIME_MINUTES} minutes. Not there? Check Spam or Junk.
      </p>

      <CodeForm />
    </>
  );
}

async function Done() {
  const [summary, photos] = await Promise.all([
    getMyProfileSummary(),
    getMyPhotos(),
  ]);

  const primary = photos.status === "ok" ? primaryPhoto(photos.data) : null;
  const name = summary.status === "ok" ? summary.displayName : "You";

  const detail =
    summary.status === "ok"
      ? [summary.course, summary.level].filter(Boolean).join(" · ")
      : "";

  return (
    <>
      <p className="mt-1 text-[22px] font-extrabold leading-[1.2]">
        {VERIFY_DONE_HEADLINE}
      </p>
      <p className="mt-2 text-[14px] leading-[1.5] text-muted">
        The badge now shows on your profile and match card. Your student email stays
        private.
      </p>

      <section className="mt-6 flex items-center gap-3.5 rounded-[20px] bg-surface-1 p-4">
        <Avatar
          name={name}
          src={primary?.url ?? null}
          size={64}
          className="bg-accent-fill text-on-accent"
        />
        <div className="min-w-0 flex-1">
          <p className="truncate text-lg font-extrabold">{name}</p>
          <div className="mt-1.5">
            <OauBadge />
          </div>
          {detail ? (
            <p className="mt-1.5 truncate text-[13px] text-muted">{detail}</p>
          ) : null}
        </div>
      </section>

      <p className="mt-2 text-xs text-muted">How you appear to others.</p>

      <Link
        href="/matches"
        className="mt-6 flex h-[var(--h-button-lg)] w-full items-center justify-center rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent"
      >
        Go to Matches
      </Link>
    </>
  );
}
