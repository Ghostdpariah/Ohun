import Link from "next/link";
import { Users } from "lucide-react";

/**
 * The stack is finished: there is nobody left to decide on.
 *
 * It is a truthful state, not a failure. The stack shrinks as you decide and
 * does not top up, and the next one is computed when the 24 hour cache lapses,
 * so "come back later" is accurate. The copy is the design's.
 */
export function EmptyState() {
  return (
    <div className="mt-[72px] flex flex-col items-center text-center">
      <div
        aria-hidden="true"
        className="flex size-[120px] items-center justify-center rounded-full bg-surface-1"
      >
        <Users size={44} strokeWidth={1.8} className="text-accent-text" />
      </div>

      <h2 className="mt-[22px] text-[22px] font-extrabold">
        You&rsquo;ve seen everyone for now
      </h2>
      <p className="mt-2.5 max-w-[300px] text-sm leading-[1.5] text-muted">
        New people show up as they join and as tastes change. Following more
        artists and pinning songs widens who you match with.
      </p>

      <Link
        href="/profile"
        className="mt-6 flex h-[52px] w-full items-center justify-center rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent"
      >
        Add to your taste
      </Link>
      <Link
        href="/matches/connections"
        className="mt-2.5 flex h-[52px] w-full items-center justify-center rounded-full bg-surface-2 text-[15px] font-bold text-text"
      >
        See your connections
      </Link>
    </div>
  );
}
