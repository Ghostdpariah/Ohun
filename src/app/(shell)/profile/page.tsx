import Link from "next/link";
import { redirect } from "next/navigation";
import { ChevronRight, SlidersHorizontal, UserPlus } from "lucide-react";
import { DatabaseError } from "@/components/database-error";
import { IdentityCard } from "@/components/profile/identity-card";
import { NameStep } from "@/components/profile/name-step";
import { PhotoStep } from "@/components/profile/photo-step";
import { PhotoVisibilitySelector } from "@/components/profile/photo-visibility";
import { PinnedSongs } from "@/components/profile/pinned-songs";
import { PrivacyNote } from "@/components/profile/privacy-note";
import { TasteChips } from "@/components/profile/taste-chips";
import { TasteStep } from "@/components/profile/taste-step";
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
  searchParams: Promise<{ error?: string; step?: string }>;
}) {
  const [{ error, step }, result] = await Promise.all([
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
  const banner = isProfileErrorCode(error)
    ? PROFILE_ERROR_MESSAGES[error]
    : null;

  /*
    Four states, in order, and only one renders.

      1. no name                      -> NameStep
      2. name, no intents             -> TasteStep
      3. ?step=photo, 1 and 2 done    -> PhotoStep
      4. everything else              -> the profile

    The first three replace the page rather than sitting on it. Each is one
    decision with one control, which is the whole reason the gates in
    src/proxy.ts send people here: a gate that drops somebody on a full
    profile screen has told them to do something without saying what.

    The order matches the gates and has to. State 2 cannot render before a
    name exists, because state 1 is showing instead.

    State 3 is the odd one: it is selected by a URL parameter rather than by
    anything stored, because skipping a photo is a legitimate end state and
    there is no column that distinguishes "skipped" from "not asked yet".
    Nothing links to ?step=photo except the redirect at the end of TasteStep,
    so once somebody reaches /feed the parameter is gone and nothing puts it
    back. Typing it by hand reopens the screen; it is an uploader with a Skip
    button, so that costs nothing.
  */
  const named = profile.display_name_set;
  const needsTaste = named && profile.intents.length === 0;
  const photoStep = named && !needsTaste && step === "photo";
  const onboarding = !named || needsTaste || photoStep;

  // Minted here, on the server, with this member's own session. The path itself
  // never reaches the client — only this expiring URL does.
  const photoUrl = await signedAvatarUrl(profile.photo_path);

  return (
    <div className="px-5 pb-6">
      <header className="flex h-16 items-center justify-between pt-3">
        <h1 className="text-[26px] font-extrabold tracking-[-0.5px]">
          Your taste
        </h1>
        {/* Hidden during onboarding: each of the three steps is one
            decision, and Settings is a door out of it. */}
        {onboarding ? null : (
          <Link
            href="/settings"
            aria-label="Settings"
            className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
          >
            <SlidersHorizontal aria-hidden="true" size={22} strokeWidth={2} />
          </Link>
        )}
      </header>

      {banner ? (
        <div
          role="alert"
          className="mb-4 rounded-input border border-danger px-4 py-3"
        >
          <p className="text-[13px] leading-[1.45] text-danger">{banner}</p>
        </div>
      ) : null}

      {!named ? (
        <NameStep />
      ) : needsTaste ? (
        <TasteStep initialGenres={profile.genres} songs={songs} />
      ) : photoStep ? (
        <PhotoStep
          displayName={profile.display_name}
          photoUrl={photoUrl}
          hasPhoto={profile.photo_path !== null}
          userId={userId}
        />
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

          {/*
            A plain link, not a fetch. The counts live on /invite, and loading
            my_member_link() here to put a number on a card would add an RPC to
            the profile screen for something nobody has asked to see yet.
          */}
          <Link
            href="/invite"
            className="mt-6 flex items-center gap-3 rounded-[20px] bg-surface-1 p-4 transition-colors hover:bg-surface-2"
          >
            <UserPlus
              aria-hidden="true"
              size={24}
              strokeWidth={2}
              className="shrink-0 text-accent-text"
            />
            <span className="min-w-0 flex-1">
              <span className="block text-[15px] font-extrabold">
                Invite friends
              </span>
              <span className="mt-0.5 block text-[13px] leading-[1.45] text-muted">
                Share your link and see how many people joined.
              </span>
            </span>
            <ChevronRight aria-hidden="true" size={18} className="shrink-0 text-muted" />
          </Link>

          <PhotoVisibilitySelector value={profile.photo_visibility} />

          <PrivacyNote />
        </>
      )}
    </div>
  );
}
