import { notFound } from "next/navigation";
import { OauBadge } from "@/components/verify/oau-badge";
import { Avatar } from "@/components/avatar";
import { ArtistActions } from "@/components/artist/artist-actions";
import { ArtistOptions } from "@/components/artist/artist-options";
import { BackButton } from "@/components/back-button";
import { DatabaseError } from "@/components/database-error";
import { FeedTrackRow } from "@/components/feed/feed-track-row";
import { QueueSource } from "@/components/player/queue-source";
import type { PlayerTrack } from "@/components/player/queue";
import { getArtistPageData } from "@/lib/artists/queries";
import { getArtistShareSlug } from "@/lib/referrals/queries";
import {
  SHARE_MESSAGE_PERSONAL,
  joinUrl,
  whatsAppShareUrl,
} from "@/lib/referrals/constants";
import { signedAvatarUrl } from "@/lib/profile/photo";
import { coverPublicUrl } from "@/lib/tracks/storage";

/**
 * A public artist page: picture, name, follower and track counts, Play and
 * Follow, and the artist's published tracks.
 *
 * No banner and one picture, per the design. No play counts either — those are
 * the artist's own numbers, shown only on their studio screen.
 *
 * The photo arrives as a storage path from artist_photo_path() and is exchanged
 * here for a signed URL. The path never reaches a client component.
 */
/** The shape of an artist id in the URL: anything else is not asked about. */
const UUID_SHAPE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export default async function ArtistPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;

  // The page's data and the Share link's slug do not depend on each other, so
  // they are asked together: the slug used to wait for the page, and the page
  // waits for nothing but the longest of them. A junk id is not sent to the
  // database at all.
  const [result, shareResult] = await Promise.all([
    getArtistPageData(id),
    UUID_SHAPE.test(id) ? getArtistShareSlug(id) : Promise.resolve(null),
  ]);

  if (result.status === "error") {
    return <DatabaseError table={result.table} error={result.error} />;
  }

  if (result.status === "not-found") notFound();

  const {
    artistId,
    artistName,
    photoPath,
    followerCount,
    tracks,
    isSelf,
    isVerified,
  } = result.data;

  const photoUrl = await signedAvatarUrl(photoPath);

  // artist_share_slug() returns null for a non-member, and for an artist whose
  // link is switched off. Both are ordinary answers, so a failed call is the
  // only thing treated as a fault — and even then the page renders without the
  // button rather than not at all: Share is one control on a page whose job is
  // playing music. (It was asked above, alongside the page's own data.)
  const shareSlug =
    shareResult && shareResult.status === "ok" && shareResult.data
      ? shareResult.data
      : null;
  const shareUrl = shareSlug ? joinUrl(shareSlug) : null;
  // WhatsApp, for a laptop with no share sheet (ArtistActions draws it only
  // there). The sharer is inviting a friend, so the personal wording.
  const whatsAppUrl = shareSlug
    ? whatsAppShareUrl(shareSlug, SHARE_MESSAGE_PERSONAL)
    : null;

  const rows = tracks.map((track) => ({
    id: track.id,
    artist_id: track.artist_id,
    title: track.title,
    genre: track.genre,
    artist_name: artistName,
    cover_url: coverPublicUrl(track.cover_thumb_path),
  }));

  // The queue Play and the rows both use. Built once so the two cannot
  // disagree about what "next" means on this page.
  const queue: PlayerTrack[] = tracks.map((track) => ({
    id: track.id,
    title: track.title,
    artist_name: artistName,
    artist_id: track.artist_id,
    genre: track.genre,
    cover_url: coverPublicUrl(track.cover_thumb_path),
    cover_full_url: coverPublicUrl(track.cover_path),
    created_at: track.created_at,
  }));

  return (
    <div className="pb-4">
      <QueueSource tracks={queue} label={artistName} />

      {/* Back, and the more-options control. It is not drawn on your own page:
          you cannot block yourself. It opens Block only until reports land
          (0030); a Report row that went nowhere would be worse than none. */}
      <header className="flex h-[72px] items-center justify-between px-5 pt-3">
        <BackButton label="Back" />
        {isSelf ? null : (
          <ArtistOptions artistId={artistId} artistName={artistName} />
        )}
      </header>

      <div className="px-5">
        <div className="mt-2 flex items-center gap-4">
          <Avatar
            name={artistName}
            src={photoUrl}
            size={88}
            fallback="silhouette"
            className="bg-accent-fill text-on-accent"
          />

          <div className="min-w-0">
            <div className="flex items-center gap-2.5">
              <h1 className="truncate text-[26px] font-extrabold leading-[1.1] tracking-[-0.5px]">
                {artistName}
              </h1>
              <span className="shrink-0 rounded-full bg-surface-2 px-2.5 py-1 text-[12px] font-bold">
                Artist
              </span>
            </div>

            {/* 0037: only where artist_oau_verified() said so. */}
            {isVerified ? <OauBadge className="mt-1.5" /> : null}

            <p className="mt-1 text-[14px] text-muted">
              {followerCount} {followerCount === 1 ? "follower" : "followers"}
              {" · "}
              {tracks.length} {tracks.length === 1 ? "track" : "tracks"}
            </p>
          </div>
        </div>

        <ArtistActions
          tracks={queue}
          label={artistName}
          artistId={artistId}
          isSelf={isSelf}
          shareUrl={shareUrl}
          whatsAppUrl={whatsAppUrl}
        />

        <h2 className="mt-6 text-lg font-extrabold">Tracks</h2>
      </div>

      {rows.length === 0 ? (
        <p className="px-5 py-8 text-center text-sm text-muted">
          No published tracks yet.
        </p>
      ) : (
        <ul className="mt-1 px-3">
          {rows.map((row) => (
            <li key={row.id}>
              <FeedTrackRow track={row} showArtist={false} />
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
