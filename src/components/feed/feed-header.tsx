import Link from "next/link";
import { Search } from "lucide-react";

export function FeedHeader() {
  return (
    <header className="flex h-16 items-center justify-between px-5 pb-1 pt-4">
      <div className="flex items-center gap-2">
        <span className="text-[26px] font-extrabold tracking-[-0.5px]">
          Ohun
        </span>
        {/* Plain text pill: no official OAU logo or crest. */}
        <span className="rounded-full bg-accent-fill px-2 py-[3px] text-xs font-extrabold text-on-accent">
          OAU
        </span>
      </div>

      <Link
        href="/search"
        aria-label="Search"
        className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
      >
        <Search aria-hidden="true" size={22} strokeWidth={2} />
      </Link>
    </header>
  );
}
