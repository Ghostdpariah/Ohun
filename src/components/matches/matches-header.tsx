import Link from "next/link";
import { Users } from "lucide-react";
import { HANDLES_HREF_FROM_MATCHES } from "@/lib/matches/handles";

/**
 * "Matches" and the Connections pill.
 *
 * The number is the TOTAL count of connections, never "unread" — there is no
 * column to count unread from, and the design draws a count, not a dot. It is
 * hidden at zero rather than drawn as a gold 0, which would read as something
 * waiting.
 */
export function MatchesHeader({
  connectionCount,
  hidePill = false,
}: {
  connectionCount: number;
  /** The no-photo screen has no pill: there is nothing to browse yet. */
  hidePill?: boolean;
}) {
  return (
    <header className="flex min-h-16 items-center justify-between pt-3">
      <h1 className="text-[26px] font-extrabold tracking-[-0.5px]">Matches</h1>

      {hidePill ? null : (
      <Link
        href="/matches/connections"
        className="flex h-11 items-center gap-2 rounded-full bg-surface-2 px-3.5 text-sm font-bold text-text transition-colors hover:bg-surface-3"
      >
        <Users aria-hidden="true" size={20} strokeWidth={2} />
        Connections
        {connectionCount > 0 ? (
          <span className="flex h-[22px] min-w-[22px] items-center justify-center rounded-full bg-accent-fill px-1.5 text-xs font-extrabold text-on-accent">
            {connectionCount}
          </span>
        ) : null}
      </Link>
      )}
    </header>
  );
}

/**
 * Shown above the band when the viewer has set no handle: a match would have no
 * way to reach them. One line, linked, and nothing else.
 */
export function NoHandlesBanner() {
  return (
    <Link
      href={HANDLES_HREF_FROM_MATCHES}
      className="mb-3 flex min-h-11 items-center rounded-2xl bg-surface-1 px-4 text-[13px] font-bold text-accent-text"
    >
      Add WhatsApp or Instagram so matches can reach you
    </Link>
  );
}
