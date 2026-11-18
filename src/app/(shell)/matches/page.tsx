import type { Metadata } from "next";
import { DatabaseError } from "@/components/database-error";
import { LogEventOnMount } from "@/components/events/log-event-on-mount";
import { MatchesHeader } from "@/components/matches/matches-header";
import { MatchesScreen } from "@/components/matches/matches-screen";
import { HandlesSavedNotice } from "@/components/profile/handles-saved-notice";
import { isHandlesSaved } from "@/lib/matches/handles";
import {
  NoPhotoState,
  type NoPhotoSlot,
} from "@/components/matches/no-photo-state";
import {
  getAmbientQueue,
  getConnectionCount,
  getMatchDetail,
  getMatches,
  getMyHandles,
} from "@/lib/matches/queries";
import type { MatchDetail } from "@/lib/matches/types";
import { getMyPhotos } from "@/lib/profile/photos";
import { getMyOauStatus } from "@/lib/verification/status";

export const metadata: Metadata = {
  title: "Matches",
};

/**
 * /matches.
 *
 * my_matches() both builds the stack (once a day, cached in the database) and
 * is the gate: a member with no photo set to Everyone gets P0046, and that
 * becomes the no-photo screen rather than an error. Browsing needs a photo for
 * the same reason appearing does — reciprocity.
 *
 * Nothing here holds a storage path past this file. The first two cards'
 * detail is fetched on the server so the screen has a face on first paint;
 * everything after is fetched by the client as cards come up, by OFFER id.
 */
export default async function MatchesPage({
  searchParams,
}: {
  searchParams: Promise<{ saved?: string }>;
}) {
  const [{ saved }, matches] = await Promise.all([searchParams, getMatches()]);

  // A save on /profile/handles lands here with saved=handles. The value is a
  // closed set: it is compared and never printed.
  const notice = isHandlesSaved(saved) ? <HandlesSavedNotice /> : null;


  if (matches.status === "error") {
    return <DatabaseError table="my_matches" error={matches.error} />;
  }

  if (matches.status === "no_photo") {
    const photos = await getMyPhotos();

    // The first three slots, as the design draws them. A failed read is an
    // empty row of slots: the page still says what to do and where to go.
    const slots: NoPhotoSlot[] =
      photos.status === "ok"
        ? photos.data.slice(0, 3).map((slot) =>
            slot
              ? {
                  url: slot.url,
                  visibility: slot.visibility,
                  takenDown: slot.takenDown,
                }
              : null,
          )
        : [null, null, null];

    // The removed variant (0030): a photo was taken down after a report, and
    // that is why nothing is set to Everyone. Read from all six slots, because
    // the removed one need not be among the three drawn.
    const removed =
      photos.status === "ok" &&
      photos.data.some((slot) => slot?.takenDown === true);

    return (
      <div className="px-5 pb-6">
        <LogEventOnMount name="matches_opened" />
        <MatchesHeader connectionCount={0} hidePill />
        {notice}
        <NoPhotoState slots={slots} removed={removed} />
      </div>
    );
  }

  const { cards } = matches;

  const [connectionCount, handles, ambientQueue, firstDetails, oau] =
    await Promise.all([
      getConnectionCount(),
      getMyHandles(),
      // No cards on load means no band, so there is no queue to fetch.
      cards.length > 0 ? getAmbientQueue() : Promise.resolve([]),
      Promise.all(cards.slice(0, 2).map((card) => getMatchDetail(card.offerId))),
      getMyOauStatus(),
    ]);

  const initialDetails: Record<string, MatchDetail> = {};

  cards.slice(0, 2).forEach((card, position) => {
    const result = firstDetails[position];
    if (result.status === "ok") initialDetails[card.offerId] = result.detail;
  });

  // A failed read of the viewer's own handles must not nag them: assume they
  // have some, and show no banner, rather than telling somebody to add what
  // they may already have.
  const hasHandles =
    handles.status === "ok"
      ? Boolean(handles.whatsapp || handles.instagram)
      : true;

  // matches_opened (0031): the member opened Matches, whatever state it is in.
  // The no-photo screen above counts too; a failed read of the stack does not,
  // because nothing opened.
  return (
    <>
      <LogEventOnMount name="matches_opened" />
      <MatchesScreen
        cards={cards}
        initialDetails={initialDetails}
        initialConnectionCount={connectionCount}
        hasHandles={hasHandles}
        ambientTracks={ambientQueue ?? []}
        notice={notice}
        // Only when the status could be read AND the member is not verified (0037): a failed
        // read, or a database without 0037, shows nothing rather than a banner that cannot work.
        showVerifyNudge={oau.status === "ok" && !oau.verified}
      />
    </>
  );
}
