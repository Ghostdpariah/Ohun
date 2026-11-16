import type { Metadata } from "next";
import { SearchScreen } from "@/components/search/search-screen";

export const metadata: Metadata = {
  title: "Search — Ohun",
};

/**
 * /search: reached from the magnifier in the feed header.
 *
 * Holds no data of its own. Everything is asked for as the member types (the
 * server action next to this file), so the page is the box and nothing else.
 * It sits inside the (shell) layout, so the player and the bottom nav stay
 * where they are and a song started here keeps playing when the screen is left.
 */
export default function SearchPage() {
  return <SearchScreen />;
}
