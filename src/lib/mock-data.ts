import type { CoverPalette, CoverShape } from "@/components/cover-art";

/**
 * PLACEHOLDER DATA for M0 only.
 * There is no database yet; this mirrors the four tracks and the new drop in
 * design/screens/feed-*.html so the shell can be reviewed against the design.
 * Replaced by Supabase queries in M3.
 */

export type Genre = "Afrobeats" | "Hip-hop" | "Gospel" | "R&B" | "Amapiano";

export type Track = {
  id: string;
  title: string;
  artist: string;
  genre: Genre;
  durationSeconds: number;
  cover: { palette: CoverPalette; shape: CoverShape };
  saved: boolean;
};

export const GENRES: Genre[] = [
  "Afrobeats",
  "Hip-hop",
  "Gospel",
  "R&B",
  "Amapiano",
];

export const TRACKS: Track[] = [
  {
    id: "library-steps",
    title: "Library Steps",
    artist: "Tobi A.",
    genre: "Hip-hop",
    durationSeconds: 194,
    cover: { palette: "blue", shape: "circle" },
    saved: true,
  },
  {
    id: "hall-week-anthem",
    title: "Hall Week Anthem",
    artist: "DJ Lumi",
    genre: "Amapiano",
    durationSeconds: 168,
    cover: { palette: "amber", shape: "triangle" },
    saved: false,
  },
  {
    id: "sunday-light",
    title: "Sunday Light",
    artist: "Zainab B.",
    genre: "Gospel",
    durationSeconds: 221,
    cover: { palette: "teal", shape: "arc" },
    saved: false,
  },
  {
    id: "ife-nights",
    title: "Ife Nights",
    artist: "Chidi E.",
    genre: "R&B",
    durationSeconds: 185,
    cover: { palette: "violet", shape: "diamond" },
    saved: false,
  },
];

/** The "New drop" hero at the top of the feed. */
export const NEW_DROP = {
  id: "midnight-at-moremi",
  badge: "New drop",
  title: "Midnight at Moremi",
  artist: "Kemi O.",
  genre: "Afrobeats" as Genre,
};

/** What the docked mini-player shows until the audio engine lands in M3. */
export const NOW_PLAYING_ID = "library-steps";

export function formatDuration(totalSeconds: number): string {
  const minutes = Math.floor(totalSeconds / 60);
  const seconds = totalSeconds % 60;
  return `${minutes}:${seconds.toString().padStart(2, "0")}`;
}
