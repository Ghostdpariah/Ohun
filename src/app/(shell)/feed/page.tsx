import { ArtistCtaButton } from "@/components/artists/artist-cta";
import { FeedHeader } from "@/components/feed/feed-header";
import { FeedHero } from "@/components/feed/feed-hero";
import { FeedTrackRow } from "@/components/feed/feed-track-row";
import { QueueSource } from "@/components/player/queue-source";
import { GenreChips } from "@/components/feed/genre-chips";
import { SaveErrorBanner } from "@/components/feed/save-error-banner";
import { DatabaseError } from "@/components/database-error";
import { cachedMyRoles } from "@/lib/artists/applications";
import { UPLOAD_CTA, artistCta } from "@/lib/artists/cta";
import { getFeedData, type FeedTrack } from "@/lib/tracks/queries";
import { coverPublicUrl } from "@/lib/tracks/storage";
import { isTrackGenre } from "@/lib/tracks/constants";
import type { PlayerTrack } from "@/components/player/queue";

/**
 * The track data the feed components need, with the cover URL already
 * resolved to a full public storage URL. The path itself never reaches a
 * client component — only the URL does.
 */
type FeedTrackView = {
  id: string;
  artist_id: string;
  title: string;
  genre: string;
  artist_name: string;
  cover_url: string | null;
};

function toView(track: FeedTrack): FeedTrackView {
  return {
    id: track.id,
    artist_id: track.artist_id,
    title: track.title,
    genre: track.genre,
    artist_name: track.artist_name,
    cover_url: coverPublicUrl(track.cover_thumb_path),
  };
}

/**
 * The queue entry. The player needs the artist id (to follow), both cover
 * sizes (thumb for the mini-player, full for Now Playing and Media Session)
 * and the publish date (for the "New this week" label).
 */
function toPlayerTrack(track: FeedTrack): PlayerTrack {
  return {
    id: track.id,
    title: track.title,
    artist_name: track.artist_name,
    artist_id: track.artist_id,
    genre: track.genre,
    cover_url: coverPublicUrl(track.cover_thumb_path),
    cover_full_url: coverPublicUrl(track.cover_path),
    created_at: track.created_at,
  };
}

export default async function FeedPage({
  searchParams,
}: {
  searchParams: Promise<{ genre?: string }>;
}) {
  const { genre: genreParam } = await searchParams;

  // An unknown value in the URL is treated as All rather than as an empty
  // genre: a typo should not look like a genre nobody has uploaded to.
  const genre = isTrackGenre(genreParam) ? genreParam : null;

  // The feed and the member's role are independent, so they are asked together.
  const [result, roles] = await Promise.all([
    getFeedData(genre),
    cachedMyRoles(),
  ]);

  if (result.status === "error") {
    return <DatabaseError table={result.table} error={result.error} />;
  }

  const { hero, tracks } = result;

  // The hero is tracks[0]. Both the card and the list render from the same
  // array, so the newest track is shown twice on purpose: once as the
  // spotlight, once as a normal row. With a genre selected, both follow it.
  const heroView = hero ? toView(hero) : null;
  const trackViews = tracks.map(toView);

  // The queue is the list in feed order, hero included. It is the filtered
  // array, so next/previous walk what is on screen — and because the provider
  // tracks the current track by id, replacing the queue never interrupts it.
  const queue = tracks.map(toPlayerTrack);

  // What Now Playing says above the cover. The queue is the feed, narrowed by
  // whichever chip is selected, so the label has to name that narrowing — a
  // fixed "Fresh from campus" would claim a Gospel queue was everything.
  const queueLabel = genre
    ? `Fresh from campus · ${genre}`
    : "Fresh from campus";

  return (
    <div className="pb-4">
      <QueueSource tracks={queue} label={queueLabel} />

      <FeedHeader />

      <GenreChips active={genre} />

      <SaveErrorBanner />

      {/*
        Visible to everyone, artist or not, and deliberately so: this is how
        somebody finds out they can become one. It says what is true for THEM
        (src/lib/artists/cta.ts): an artist is offered the upload screen, anybody
        else is invited to apply, and somebody whose application is open is told
        it is being looked at. All three keep this place and this style.

        If the role cannot be read, the old button stands: "Upload a track" goes
        to /upload, which sends a non-artist on to /become-artist, so a failed
        read never shows somebody the wrong thing, only the old thing.
      */}
      <div className="px-5 pb-1 pt-2">
        <ArtistCtaButton
          cta={roles.status === "ok" ? artistCta(roles.data) : UPLOAD_CTA}
        />
      </div>

      {heroView ? <FeedHero track={heroView} /> : null}

      <div className="flex items-baseline justify-between px-5 pb-1 pt-5">
        <h2 className="text-lg font-extrabold">Fresh from campus</h2>
      </div>

      {trackViews.length === 0 ? (
        <p className="px-5 py-8 text-center text-sm text-muted">
          {genre
            ? `No tracks in ${genre} yet`
            : "No tracks yet. Be the first to share something."}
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
    </div>
  );
}
