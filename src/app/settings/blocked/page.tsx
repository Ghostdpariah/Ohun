import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ChevronLeft } from "lucide-react";
import { DatabaseError } from "@/components/database-error";
import { BlockedList } from "@/components/safety/blocked-list";
import { getMyBlocks } from "@/lib/blocks/queries";
import { timeAgo } from "@/lib/time";

export const metadata: Metadata = {
  title: "Blocked people — Ohun",
};

/**
 * Settings > Blocked people: the blocks the member made, to see and undo them.
 *
 * Built from the blocked-people screen, with one line of copy changed. The
 * design says unblocking "lets you see each other again"; since the ever-blocked
 * rule (0029, DECISIONS Safety (M5) ruling 2) that is true of music and pages and
 * false of Matches, where an unblocked pair never returns. The line says both.
 *
 * Only blocks the member MADE are listed. A block made of them is never shown
 * anywhere, and nothing in the database can be asked for it.
 */
export default async function BlockedPeoplePage() {
  const result = await getMyBlocks();

  if (result.status === "signed_out") redirect("/signup");

  if (result.status === "error") {
    return <DatabaseError table="my_blocks" error={result.error} />;
  }

  const rows = result.blocks.map((block) => {
    const ago = timeAgo(block.blockedAt);

    return {
      blockId: block.blockId,
      displayName: block.displayName,
      when: ago ? `Blocked ${ago}` : "Blocked",
    };
  });

  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center gap-3 pt-3">
        <Link
          href="/settings"
          aria-label="Back to settings"
          className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2} />
        </Link>
        <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">
          Blocked people
        </h1>
      </header>

      <p className="mt-1 text-[13px] leading-[1.5] text-muted">
        You can’t see each other anywhere on Ohun. Unblocking brings back their
        music and page, but never a connection or a match.
      </p>

      <BlockedList initial={rows} />
    </div>
  );
}
