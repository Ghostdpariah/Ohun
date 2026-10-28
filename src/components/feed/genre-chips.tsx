"use client";

import { useState } from "react";
import { GENRES } from "@/lib/mock-data";

const FILTERS = ["All", ...GENRES];

/**
 * Genre chips. Selection is visual only in M0 — filtering the feed against
 * real tracks lands with the feed query in M3.
 */
export function GenreChips() {
  const [active, setActive] = useState<string>("All");

  return (
    <div
      role="group"
      aria-label="Filter by genre"
      className="flex gap-2 overflow-x-auto px-5 pb-1 pt-2 [-ms-overflow-style:none] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
    >
      {FILTERS.map((filter) => {
        const selected = active === filter;
        return (
          <button
            key={filter}
            type="button"
            aria-pressed={selected}
            onClick={() => setActive(filter)}
            className={[
              "h-[var(--h-chip)] shrink-0 whitespace-nowrap rounded-chip px-4 text-sm transition-colors",
              selected
                ? "bg-accent-fill font-extrabold text-on-accent"
                : "bg-surface-2 font-bold text-text hover:bg-surface-3",
            ].join(" ")}
          >
            {filter}
          </button>
        );
      })}
    </div>
  );
}
