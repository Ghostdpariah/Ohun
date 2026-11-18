import Link from "next/link";
import { redirect } from "next/navigation";
import {
  AtSign,
  BadgeCheck,
  ChevronRight,
  SlidersHorizontal,
  Sparkles,
  UserPlus,
} from "lucide-react";
import { ArtistCtaRow } from "@/components/artists/artist-cta";
import { DatabaseError } from "@/components/database-error";
import { IdentityCard } from "@/components/profile/identity-card";
import { NameStep } from "@/components/profile/name-step";
import { PhotoGrid } from "@/components/profile/photo-grid";
import { PhotoStep } from "@/components/profile/photo-step";
import { PinnedSongs } from "@/components/profile/pinned-songs";
import { PrivacyNote } from "@/components/profile/privacy-note";
import { AboutForm } from "@/components/profile/about-form";
import { VerifyNudge } from "@/components/verify/verify-nudge";
import { getMyProfileSummary } from "@/lib/profile/about";
import { getMyOauStatus } from "@/lib/verification/status";
import { VERIFY_HEADLINE, VERIFY_PATH } from "@/lib/verification/constants";
import { TasteChips } from "@/components/profile/taste-chips";
import { TasteStep } from "@/components/profile/taste-step";
import { cachedMyRoles } from "@/lib/artists/applications";
import { artistCta } from "@/lib/artists/cta";
import { MAX_PINNED_SONGS } from "@/lib/profile/constants";
import {
  PROFILE_ERROR_MESSAGES,
  isProfileErrorCode,
} from "@/lib/profile/errors";
import { getProfilePageData } from "@/lib/profile/queries";
import { getMyPhotos, primaryPhoto } from "@/lib/profile/photos";
import { HandlesSavedNotice } from "@/components/profile/handles-saved-notice";
import { handlesSummary, isHandlesSaved } from "@/lib/matches/handles";

export default async function ProfilePage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; step?: string; saved?: string }>;
}) {
  const [{ error, step, saved }, result, photos, roles, about, oau] =
    await Promise.all([
      searchParams,
      getProfilePageData(),
      getMyPhotos(),
      cachedMyRoles(),
      getMyProfileSummary(),
      getMyOauStatus(),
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
      3. ?step=about, 1 and 2 done    -> the optional About-you step (0037), with Skip
      4. ?step=photo, 1 and 2 done    -> PhotoStep
      5. everything else              -> the profile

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
  const aboutStep = named && !needsTaste && step === "about";
  const photoStep = named && !needsTaste && step === "photo";
  const onboarding = !named || needsTaste || aboutStep || photoStep;

  // The About-you step is optional AND depends on 0037's columns. Where they are not there
  // (or cannot be read) the step is skipped on to the photo step rather than trapping anybody.
  if (aboutStep && (about.status !== "ok" || !about.available)) {
    redirect("/profile?step=photo");
  }

  /*
    Photos come from profile_photos now (0022), not profiles.photo_path, which
    0032 dropped.

    A failed read is a null grid, not a dead page: PhotoGrid says so in its own
    section and everything else still renders. The signed URLs were minted
    inside getMyPhotos(), on the server; the paths they were made from stop at
    PhotoGrid.
  */
  const grid = photos.status === "ok" ? photos.data : null;
  const primary = grid ? primaryPhoto(grid) : null;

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

      {/* A save on /profile/handles returns here with saved=handles, a closed
          value that is compared and never printed. */}
      {isHandlesSaved(saved) ? <HandlesSavedNotice /> : null}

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
      ) : aboutStep && about.status === "ok" ? (
        <>
          <h2 className="mt-2 text-lg font-extrabold">About you</h2>
          <AboutForm
            variant="onboarding"
            initialCourse={about.course}
            initialLevel={about.level}
            initialSkills={about.musicSkills}
            initialPromptKey={about.promptKey}
            initialPromptAnswer={about.promptAnswer}
          />
        </>
      ) : photoStep ? (
        <PhotoStep
          displayName={profile.display_name}
          photo={primary ? { url: primary.url, visibility: primary.visibility } : null}
          userId={userId}
          unavailable={grid === null}
        />
      ) : (
        <>
          {/* 0037: only where the status could be read and the member is not verified. */}
          {oau.status === "ok" && !oau.verified ? (
            <VerifyNudge className="mt-2" />
          ) : null}

          <IdentityCard
            displayName={profile.display_name}
            photoUrl={primary?.url ?? null}
            verified={oau.status === "ok" && oau.verified}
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

          {/*
            Which handles are set, and the way to the page that edits them.
            The values themselves are not shown here: this row says WHETHER a
            match can reach you, and /profile/handles says how.
          */}
          <Link
            href="/profile/handles"
            className="mt-3 flex items-center gap-3 rounded-[20px] bg-surface-1 p-4 transition-colors hover:bg-surface-2"
          >
            <AtSign
              aria-hidden="true"
              size={24}
              strokeWidth={2}
              className="shrink-0 text-accent-text"
            />
            <span className="min-w-0 flex-1">
              <span className="block text-[15px] font-extrabold">
                How matches reach you
              </span>
              <span className="mt-0.5 block text-[13px] leading-[1.45] text-muted">
                {handlesSummary(profile.whatsapp, profile.instagram)}
              </span>
            </span>
            <ChevronRight aria-hidden="true" size={18} className="shrink-0 text-muted" />
          </Link>

          {/* About you (0037): course, level, skills and a prompt, shown on the match card. */}
          {about.status === "ok" && about.available ? (
            <Link
              href="/profile/about"
              className="mt-3 flex items-center gap-3 rounded-[20px] bg-surface-1 p-4 transition-colors hover:bg-surface-2"
            >
              <Sparkles
                aria-hidden="true"
                size={24}
                strokeWidth={2}
                className="shrink-0 text-accent-text"
              />
              <span className="min-w-0 flex-1">
                <span className="block text-[15px] font-extrabold">About you</span>
                <span className="mt-0.5 block truncate text-[13px] leading-[1.45] text-muted">
                  {[about.course, about.level].filter(Boolean).join(" · ") ||
                    "Add your course, what you do in music and a prompt."}
                </span>
              </span>
              <ChevronRight aria-hidden="true" size={18} className="shrink-0 text-muted" />
            </Link>
          ) : null}

          {/* Verification, kept reachable after the nudge has been dismissed. */}
          {oau.status === "ok" && !oau.verified ? (
            <Link
              href={VERIFY_PATH}
              className="mt-3 flex items-center gap-3 rounded-[20px] bg-surface-1 p-4 transition-colors hover:bg-surface-2"
            >
              <BadgeCheck
                aria-hidden="true"
                size={24}
                strokeWidth={2}
                className="shrink-0 text-accent-text"
              />
              <span className="min-w-0 flex-1">
                <span className="block text-[15px] font-extrabold">
                  {VERIFY_HEADLINE}
                </span>
                <span className="mt-0.5 block text-[13px] leading-[1.45] text-muted">
                  Verified people rank higher in Matches.
                </span>
              </span>
              <ChevronRight aria-hidden="true" size={18} className="shrink-0 text-muted" />
            </Link>
          ) : null}

          {/*
            The way to make music, in the one form that is true for this member
            (src/lib/artists/cta.ts), because this is the second place people
            look for it. When the role cannot be read the row is left out: there
            was no row here before, and a wrong one is worse than none.
          */}
          {roles.status === "ok" ? (
            <ArtistCtaRow cta={artistCta(roles.data)} className="mt-3" />
          ) : null}

          <PhotoGrid grid={grid} userId={userId} isArtist={isArtist} />

          <PrivacyNote />
        </>
      )}
    </div>
  );
}
