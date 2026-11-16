import Link from "next/link";
import { TRACK_GENRES, type TrackGenre } from "@/lib/tracks/constants";

type GenreChipsProps = {
  /** The genre currently filtering the feed, or null for All. */
  active: TrackGenre | null;
};

/**
 * The genre filter.
 *
 * Plain links rather than buttons with state: the filter lives in the URL, so
 * it survives a refresh, can be shared, and the back gesture undoes it. It also
 * keeps this a server component — no client JavaScript for a row of chips.
 *
 * Eight genres plus All, scrolled horizontally. The design shows five, but
 * tracks can be Amapiano, Highlife, Alté or Other, and a chip that does not
 * exist would make those tracks reachable only under All.
 *
 * It is an ordinary overflow-x: auto row, so a swipe scrolls it with no script
 * (the global touch-action on links is `manipulation`, which still allows
 * panning), and the scrollbar is hidden. The soft fade on the right edge is what
 * tells somebody there is more: it is as wide as the row's right padding, so
 * once the row is scrolled to its end the last chip sits clear of it.
 */
export function GenreChips({ active }: GenreChipsProps) {
  const options: Array<{ label: string; genre: TrackGenre | null }> = [
    { label: "All", genre: null },
    ...TRACK_GENRES.map((genre) => ({ label: genre, genre })),
  ];

  return (
    <div className="relative">
      <nav
        aria-label="Filter by genre"
        className="flex gap-2 overflow-x-auto pb-1 pl-5 pr-8 pt-2 [-ms-overflow-style:none] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
      >
        {options.map(({ label, genre }) => {
          const selected = genre === active;
          const href = genre
            ? `/feed?genre=${encodeURIComponent(genre)}`
            : "/feed";

          return (
            <Link
              key={label}
              href={href}
              // A filter change should not throw the page back to the top.
              scroll={false}
              aria-current={selected ? "page" : undefined}
              className={[
                "flex h-[var(--h-chip)] shrink-0 items-center whitespace-nowrap rounded-chip px-4 text-sm transition-colors",
                selected
                  ? "bg-accent-fill font-extrabold text-on-accent"
                  : "bg-surface-2 font-bold text-text hover:bg-surface-3",
              ].join(" ")}
            >
              {label}
            </Link>
          );
        })}
      </nav>
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-y-0 right-0 w-8 bg-linear-to-l from-bg to-transparent"
      />
    </div>
  );
}
