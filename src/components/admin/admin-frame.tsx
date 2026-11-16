import Link from "next/link";
import { ChevronLeft } from "lucide-react";
import { REFERRAL_ERRORS } from "@/lib/referrals/messages";

/**
 * The shell every /admin screen sits in: a centred column, a back button, a
 * title, and an optional control on the right. Back goes to the hub (/admin);
 * the hub itself passes `backHref="/settings"`, where its row lives.
 *
 * Extracted from /admin/links when the second and third of these screens
 * landed. Three copies of one header is three places for a back button to
 * point somewhere different.
 *
 * Outside the (shell) group, like /invite and /settings: these are pushed
 * screens with a back button, not tabs.
 */
export function AdminFrame({
  title,
  action,
  backHref = "/admin",
  children,
}: {
  title: string;
  action?: React.ReactNode;
  backHref?: string;
  children: React.ReactNode;
}) {
  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center gap-3 pt-3">
        <Link
          href={backHref}
          aria-label="Back"
          className="flex size-11 shrink-0 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2} />
        </Link>
        <h1 className="min-w-0 flex-1 text-[22px] font-extrabold tracking-[-0.4px]">
          {title}
        </h1>
        {action}
      </header>

      {children}
    </div>
  );
}

/**
 * Not allowed in.
 *
 * Takes the copy from the shared map, keyed by the name the RPC would have
 * raised, so somebody who navigates here directly and somebody whose action is
 * refused read the same sentence. There is no retry and nothing to act on.
 *
 * Worth being clear about what this is: it is NOT the boundary. Every function
 * behind these screens raises manager_only or admin_only in Postgres, against
 * profiles rows the caller cannot read. The anon key is public, so a Server
 * Action is as reachable as any page — this decides what to render, and the
 * database decides what happens.
 */
export function AdminRefusal({
  reason,
}: {
  reason: "manager_only" | "admin_only";
}) {
  const copy = REFERRAL_ERRORS[reason];

  return (
    <div className="mt-6 rounded-[20px] bg-surface-1 p-6">
      <h2 className="text-[22px] font-extrabold leading-[1.15] tracking-[-0.4px]">
        {copy.title}
      </h2>
      <p className="mt-2.5 text-[15px] leading-[1.5] text-muted">{copy.body}</p>

      {/* Everybody who can see this screen is a manager or an admin (the layout
          sees to that), so the way out is the hub, not the member's profile. */}
      <Link
        href="/admin"
        className="mt-5 inline-flex h-[var(--h-button)] items-center justify-center rounded-full bg-surface-2 px-5 text-sm font-bold text-text transition-colors hover:bg-surface-3"
      >
        Back to Admin
      </Link>
    </div>
  );
}
