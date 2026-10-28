import { FeedHeader } from "@/components/feed/feed-header";
import { GenreChips } from "@/components/feed/genre-chips";
import { NewDropCard } from "@/components/feed/new-drop-card";
import { TrackRow } from "@/components/feed/track-row";
import { NOW_PLAYING_ID, TRACKS } from "@/lib/mock-data";

export default function FeedPage() {
  return (
    <div className="pb-4">
      <FeedHeader />
      <GenreChips />
      <NewDropCard />

      <div className="flex items-baseline justify-between px-5 pb-1 pt-5">
        <h2 className="text-lg font-extrabold">Fresh from campus</h2>
        <button
          type="button"
          className="text-[13px] font-bold text-accent-text underline underline-offset-2 dark:no-underline"
        >
          See all
        </button>
      </div>

      <ul className="px-3">
        {TRACKS.map((track) => (
          <li key={track.id}>
            <TrackRow track={track} nowPlaying={track.id === NOW_PLAYING_ID} />
          </li>
        ))}
      </ul>
    </div>
  );
}
