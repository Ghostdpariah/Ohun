import Link from "next/link";
import { ChevronRight } from "lucide-react";
import { cn } from "@/lib/utils";

/**
 * One card on the /admin hub: a title, a line saying what it is for, and, when it
 * could be read, a number or a state.
 *
 * `badge` is OPTIONAL and its absence is normal: a count that failed to load is
 * left off rather than drawn as 0, which would read as "nothing to do".
 *
 * `attention` is for a count that is WORK WAITING (open reports, pending
 * requests): above zero it is the gold pill (background use of the accent, with
 * its own text colour, as everywhere). Every other badge (the size of the team,
 * a switch's state) is quiet, because a number that is not a to-do should not
 * look like one.
 */
export function HubCard({
  href,
  title,
  description,
  badge,
  badgeLabel,
  attention = false,
}: {
  href: string;
  title: string;
  description: string;
  badge?: number | string | null;
  /** What the badge means, for a screen reader: "3 open reports". */
  badgeLabel?: string;
  attention?: boolean;
}) {
  const hasBadge = badge !== undefined && badge !== null;
  const hot = attention && typeof badge === "number" && badge > 0;

  return (
    <Link
      href={href}
      className="flex min-h-[76px] items-center gap-3 rounded-[20px] bg-surface-1 p-4 transition-colors hover:bg-surface-2"
    >
      <span className="min-w-0 flex-1">
        <span className="block text-[17px] font-extrabold leading-tight">
          {title}
        </span>
        <span className="mt-1 block text-[13px] leading-[1.45] text-muted">
          {description}
        </span>
      </span>

      {hasBadge ? (
        <span
          aria-label={badgeLabel}
          className={cn(
            "flex h-7 min-w-7 shrink-0 items-center justify-center rounded-full px-2.5 text-sm font-extrabold",
            hot ? "bg-accent-fill text-on-accent" : "bg-surface-2 text-muted",
          )}
        >
          {badge}
        </span>
      ) : null}

      <ChevronRight aria-hidden="true" size={18} className="shrink-0 text-muted" />
    </Link>
  );
}
