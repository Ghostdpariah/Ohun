"use client";

import Link from "next/link";
import { Search } from "lucide-react";
import { clearSearchSession } from "@/lib/search/session";

/**
 * The magnifier in the feed header.
 *
 * Opening search FROM HERE is a fresh search, so whatever the tab remembered is
 * dropped first. Coming back to the screen (Back from an artist's page) does not
 * pass through here, which is the whole difference between a new search and a
 * returning one. Without this, a search from an hour ago would greet somebody
 * who only wanted to look something up.
 */
export function SearchLink() {
  return (
    <Link
      href="/search"
      aria-label="Search"
      onClick={clearSearchSession}
      className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
    >
      <Search aria-hidden="true" size={22} strokeWidth={2} />
    </Link>
  );
}
