import { ChevronLeft, ChevronRight } from "lucide-react";
import Link from "next/link";
import { DatabaseError } from "@/components/database-error";
import { InviteFansCard } from "@/components/upload/invite-fans-card";
import { NotArtistPage } from "@/components/upload/not-artist";
import { UploadForm } from "@/components/upload/upload-form";
import { YourTracks } from "@/components/upload/your-tracks";
import { cachedMyRoles } from "@/lib/artists/applications";
import { getUploadPageData } from "@/lib/tracks/queries";
import { UPLOAD_ERROR_MESSAGES, isUploadErrorCode } from "@/lib/tracks/errors";

export default async function UploadPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string }>;
}) {
  const [{ error: urlError }, result] = await Promise.all([
    searchParams,
    getUploadPageData(),
  ]);

  if (result.status === "error") {
    return <DatabaseError table={result.table} error={result.error} />;
  }

  const { data } = result;

  /*
    Only on this branch, and only after isArtist is known to be false: an
    artist reaching their own studio should not pay for a question about an
    application they do not have. cachedMyRoles() is request-scoped, so it
    costs one RPC here and nothing anywhere else in the render.

    A failed read degrades to null, which NotArtistPage draws as "here is the
    way in" — the same screen somebody who has never applied gets. Taking the
    page down over it would remove the only signpost this person has.
  */
  if (!data.isArtist) {
    const roles = await cachedMyRoles();

    return (
      <NotArtistPage
        status={roles.status === "ok" ? roles.data.applicationStatus : null}
      />
    );
  }

  // A fixed code, looked up in one map. An unknown code renders nothing —
  // the page never prints a string that arrived in the URL.
  const errorMessage = isUploadErrorCode(urlError)
    ? UPLOAD_ERROR_MESSAGES[urlError]
    : null;

  return (
    <div className="px-5 pb-10">
      <header className="flex h-16 items-center gap-3 pt-3">
        <Link
          href="/feed"
          aria-label="Back"
          className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2} />
        </Link>
        <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">
          Your studio
        </h1>

        {/* my_follower_count() (0012): a count, never who follows you. */}
        <span className="ml-auto rounded-full bg-surface-2 px-3 py-1 text-[12px] font-bold text-muted">
          {data.followerCount}{" "}
          {data.followerCount === 1 ? "follower" : "followers"}
        </span>
      </header>

      {errorMessage ? (
        <div
          role="alert"
          className="mb-4 rounded-input border border-danger px-4 py-3"
        >
          <p className="text-[13px] leading-[1.45] text-danger">
            {errorMessage}
          </p>
        </div>
      ) : null}

      {/*
        The only way an artist can reach their own page.
        /artists/[id] is linked from feed rows, the feed hero and Now Playing,
        and all three point at whoever made the track you are looking at — so
        before this, an artist could only get to their own page by finding one
        of their own tracks in the feed, and an artist with nothing published
        could not get there at all.

        artists.id IS profiles.id (0009), so the caller's own user id is the
        route. The link does not depend on artistName: a name makes the row
        say more, but the way to the page should not disappear with it.
      */}
      <Link
        href={`/artists/${data.userId}`}
        className="mb-4 flex items-center gap-3 rounded-input bg-surface-1 px-4 py-3 transition-colors hover:bg-surface-2"
      >
        <span className="min-w-0 flex-1 text-sm text-muted">
          {data.artistName ? (
            <>
              Publishing as{" "}
              <span className="font-bold text-text">{data.artistName}</span>
            </>
          ) : (
            "Your artist page"
          )}
        </span>
        <span className="shrink-0 text-[13px] font-bold text-accent-text">
          See your page
        </span>
        <ChevronRight
          aria-hidden="true"
          size={18}
          className="shrink-0 text-muted"
        />
      </Link>

      <UploadForm
        userId={data.userId}
        artistName={data.artistName}
        publishedCount={data.publishedCount}
      />

      <YourTracks tracks={data.tracks} />

      {/* Fetches my_artist_link() itself and renders nothing when there is no
          link, so this page does not have to know anything about referrals. */}
      <InviteFansCard />
    </div>
  );
}
