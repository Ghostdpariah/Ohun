import Link from "next/link";
import { ChartColumn } from "lucide-react";

/**
 * The chart has nothing to show, and says which of two different reasons it is.
 *
 * "The first chart drops Monday" is the beginning of the app: no full week has
 * finished with listening in it yet, so there is no chart for anybody.
 *
 * "No chart this week" is a chart that exists and is empty for this member:
 * nothing qualified last week, or nothing they are able to see. The two are not
 * the same sentence on purpose, and neither blames the member.
 */
export function ChartEmpty({
  title,
  children,
}: {
  title: string;
  children: React.ReactNode;
}) {
  return (
    <div className="mt-4 flex flex-col items-center rounded-[20px] bg-surface-1 px-6 py-10 text-center">
      <ChartColumn aria-hidden="true" size={36} className="text-muted" />
      <h2 className="mt-3 text-lg font-extrabold">{title}</h2>
      <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">{children}</p>
      <Link
        href="/feed"
        className="mt-5 flex h-[var(--h-button)] items-center justify-center rounded-button bg-accent-fill px-6 text-sm font-extrabold text-on-accent"
      >
        Go to the feed
      </Link>
    </div>
  );
}
