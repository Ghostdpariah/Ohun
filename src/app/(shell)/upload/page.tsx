import { ChevronLeft } from "lucide-react";
import Link from "next/link";
import { DatabaseError } from "@/components/database-error";
import { InviteFansCard } from "@/components/upload/invite-fans-card";
import { NotArtistPage } from "@/components/upload/not-artist";
import { UploadForm } from "@/components/upload/upload-form";
import { YourTracks } from "@/components/upload/your-tracks";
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

  if (!data.isArtist) {
    return <NotArtistPage />;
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

      {data.artistName ? (
        <p className="mb-4 text-sm text-muted">
          Publishing as{" "}
          <span className="font-bold text-text">{data.artistName}</span>
        </p>
      ) : null}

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
