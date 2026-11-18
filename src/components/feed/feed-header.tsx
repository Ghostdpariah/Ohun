import { SearchLink } from "@/components/search/search-link";
import { CAMPUS_SHORT } from "@/lib/brand";
import { Wordmark } from "@/components/wordmark";

export function FeedHeader() {
  return (
    <header className="flex h-16 items-center justify-between px-5 pb-1 pt-4">
      <div className="flex items-center gap-2">
        <Wordmark className="text-[26px] tracking-[-0.5px]" />
        {/* Plain text pill: no official OAU logo or crest. */}
        <span className="rounded-full bg-accent-fill px-2 py-[3px] text-xs font-extrabold text-on-accent">
          {CAMPUS_SHORT}
        </span>
      </div>

      <SearchLink />
    </header>
  );
}
