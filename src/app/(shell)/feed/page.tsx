import Link from "next/link";
import { Upload } from "lucide-react";
import { FeedHeader } from "@/components/feed/feed-header";
import { FeedHero } from "@/components/feed/feed-hero";
import { FeedTrackRow } from "@/components/feed/feed-track-row";
import { FeedPlayer } from "@/components/feed/feed-player";
import { DatabaseError } from "@/components/database-error";
import { getFeedData, type FeedTrack } from "@/lib/tracks/queries";
import { coverPublicUrl } from "@/lib/tracks/storage";

/**
 * The track data the feed components need, with the cover URL already
 * resolved to a full public storage URL. The path itself never reaches a
 * client component — only the URL does.
 */
type FeedTrackView = {
  id: string;
  title: string;
  genre: string;
  artist_name: string;
  cover_url: string | null;
};

type PlayerTrackView = {
  id: string;
  title: string;
  artist_name: string;
  cover_url: string | null;
};

function toView(track: FeedTrack): FeedTrackView {
  return {
    id: track.id,
    title: track.title,
    genre: track.genre,
    artist_name: track.artist_name,
    cover_url: coverPublicUrl(track.cover_thumb_path),
  };
}

function toPlayerView(track: FeedTrack): PlayerTrackView {
  return {
    id: track.id,
    title: track.title,
    artist_name: track.artist_name,
    cover_url: coverPublicUrl(track.cover_thumb_path),
  };
}

export default async function FeedPage() {
  const result = await getFeedData();

  if (result.status === "error") {
    return <DatabaseError table={result.table} error={result.error} />;
  }

  const { hero, tracks } = result;

  // The hero is tracks[0]. Both the card and the list render from the same
  // array, so the newest track is shown twice on purpose: once as the
  // spotlight, once as a normal row.
  const heroView = hero ? toView(hero) : null;
  const trackViews = tracks.map(toView);
  const playerTracks = tracks.map(toPlayerView);

  return (
    <div className="pb-4">
      <FeedHeader />

      {/* Upload link for artists — visible to everyone, the upload page
          explains the artist requirement to non-artists. */}
      <div className="px-5 pb-1 pt-2">
        <Link
          href="/upload"
          className="flex h-[var(--h-button)] w-full items-center justify-center gap-2 rounded-button bg-surface-2 text-sm font-bold text-text transition-colors hover:bg-surface-3"
        >
          <Upload aria-hidden="true" size={18} strokeWidth={2} />
          Upload a track
        </Link>
      </div>

      {heroView ? <FeedHero track={heroView} /> : null}

      <div className="flex items-baseline justify-between px-5 pb-1 pt-5">
        <h2 className="text-lg font-extrabold">Fresh from campus</h2>
      </div>

      {trackViews.length === 0 ? (
        <p className="px-5 py-8 text-center text-sm text-muted">
          No tracks yet. Be the first to share something.
        </p>
      ) : (
        <ul className="px-3">
          {trackViews.map((track) => (
            <li key={track.id}>
              <FeedTrackRow track={track} />
            </li>
          ))}
        </ul>
      )}

      <FeedPlayer tracks={playerTracks} />
    </div>
  );
}
