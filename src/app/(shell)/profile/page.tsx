import Link from "next/link";
import { redirect } from "next/navigation";
import { SlidersHorizontal } from "lucide-react";
import { DatabaseError } from "@/components/database-error";
import { IdentityCard } from "@/components/profile/identity-card";
import { NameStep } from "@/components/profile/name-step";
import { PhotoVisibilitySelector } from "@/components/profile/photo-visibility";
import { PinnedSongs } from "@/components/profile/pinned-songs";
import { PrivacyNote } from "@/components/profile/privacy-note";
import { TasteChips } from "@/components/profile/taste-chips";
import { MAX_PINNED_SONGS } from "@/lib/profile/constants";
import {
  PROFILE_ERROR_MESSAGES,
  isProfileErrorCode,
} from "@/lib/profile/errors";
import { getProfilePageData } from "@/lib/profile/queries";
import { signedAvatarUrl } from "@/lib/profile/photo";

export default async function ProfilePage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string }>;
}) {
  const [{ error }, result] = await Promise.all([
    searchParams,
    getProfilePageData(),
  ]);

  // A failed lookup is not a missing profile: show the fault rather than
  // bouncing the person to /signup as if they were never invited.
  if (result.status === "error") {
    return <DatabaseError table={result.table} error={result.error} />;
  }

  // The proxy already guarantees a session and a profile; this is the belt.
  if (result.status === "no-profile") {
    redirect("/signup?error=invite_required");
  }

  const { profile, songs, isArtist, userId } = result.data;
  const named = profile.display_name_set;
  const banner = isProfileErrorCode(error)
    ? PROFILE_ERROR_MESSAGES[error]
    : null;

  // Minted here, on the server, with this member's own session. The path itself
  // never reaches the client — only this expiring URL does.
  const photoUrl = await signedAvatarUrl(profile.photo_path);

  return (
    <div className="px-5 pb-6">
      <header className="flex h-16 items-center justify-between pt-3">
        <h1 className="text-[26px] font-extrabold tracking-[-0.5px]">
          Your taste
        </h1>
        {named ? (
          <Link
            href="/settings"
            aria-label="Settings"
            className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
          >
            <SlidersHorizontal aria-hidden="true" size={22} strokeWidth={2} />
          </Link>
        ) : null}
      </header>

      {banner ? (
        <div
          role="alert"
          className="mb-4 rounded-input border border-danger px-4 py-3"
        >
          <p className="text-[13px] leading-[1.45] text-danger">{banner}</p>
        </div>
      ) : null}

      {/* Nothing else is shown until the person has chosen a name. */}
      {!named ? (
        <NameStep />
      ) : (
        <>
          <IdentityCard
            displayName={profile.display_name}
            photoUrl={photoUrl}
            hasPhoto={profile.photo_path !== null}
            userId={userId}
            isArtist={isArtist}
          />

          <div className="mt-6 flex items-baseline justify-between">
            <h2 className="text-lg font-extrabold">Your 3 songs</h2>
            <span className="text-[13px] text-muted">
              {songs.length} of {MAX_PINNED_SONGS}
            </span>
          </div>
          <p className="mt-0.5 text-[13px] text-muted">
            Pin the songs that say the most about you.
          </p>

          <PinnedSongs songs={songs} />

          <TasteChips genres={profile.genres} intents={profile.intents} />

          <PhotoVisibilitySelector value={profile.photo_visibility} />

          <PrivacyNote />
        </>
      )}
    </div>
  );
}
