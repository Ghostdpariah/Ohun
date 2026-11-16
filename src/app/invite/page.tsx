import type { Metadata } from "next";
import Link from "next/link";
import { ChevronLeft, ShieldCheck } from "lucide-react";
import { DatabaseError } from "@/components/database-error";
import { LinkPanel } from "@/components/invite/link-panel";
import { getMyMemberLink } from "@/lib/referrals/queries";
import { joinUrl, joinUrlForDisplay, whatsAppShareUrl } from "@/lib/referrals/constants";

export const metadata: Metadata = {
  title: "Invite friends — Ohun",
};

const WHATSAPP_MESSAGE =
  "I'm on Ohun — campus music, and it matches you with people who like the same stuff. Here's my invite:";

/**
 * /invite — every member's own link.
 *
 * Outside the (shell) group on purpose: this is a pushed screen with a back
 * button, like Settings, not a tab. The bottom nav has four tabs and adding a
 * fifth would crowd them below the 44px minimum.
 *
 * The URLs are built here, on the server, and passed down as strings. joinUrl()
 * calls siteUrl(), which throws when NEXT_PUBLIC_SITE_URL is missing in
 * production — a useful failure in a server render and a blank screen in a
 * browser bundle.
 */
export default async function InvitePage() {
  const result = await getMyMemberLink();

  if (result.status === "error") {
    return (
      <Shell>
        <DatabaseError table="my_member_link" error={result.error} />
      </Shell>
    );
  }

  const link = result.data;

  return (
    <Shell>
      <p className="mt-1 text-[15px] leading-[1.5] text-muted">
        Share your link. Friends join in one tap, and you’ll see how many came.
      </p>

      {link ? (
        <LinkPanel
          link={link}
          displayUrl={joinUrlForDisplay(link.slug)}
          url={joinUrl(link.slug)}
          whatsAppUrl={whatsAppShareUrl(link.slug, WHATSAPP_MESSAGE)}
        />
      ) : (
        /*
          No link is a legitimate state, not an error: a profile created before
          0016 and never reached by its backfill has none. Every profile made
          since gets one from the trigger, so this should be empty in practice —
          but rendering an error for it would be a lie about what is wrong.
        */
        <div className="mt-5 rounded-[20px] bg-surface-1 p-4">
          <p className="text-sm font-bold">You do not have a link yet</p>
          <p className="mt-1.5 text-[13px] leading-[1.45] text-muted">
            Tell us and we will sort it out — every member is meant to have one.
          </p>
        </div>
      )}

      <div className="mt-3 flex items-start gap-3 px-4 py-3.5">
        <ShieldCheck
          aria-hidden="true"
          size={24}
          strokeWidth={2}
          className="shrink-0 text-accent-text"
        />
        <p className="text-[13px] leading-[1.5] text-muted">
          You’ll only ever see counts, never who joined. “Active” means they
          played a track in their first week.
        </p>
      </div>
    </Shell>
  );
}

function Shell({ children }: { children: React.ReactNode }) {
  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center gap-3 pt-3">
        <Link
          href="/profile"
          aria-label="Back"
          className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2} />
        </Link>
        <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">
          Invite friends
        </h1>
      </header>

      {children}
    </div>
  );
}
