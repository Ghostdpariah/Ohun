"use client";

import { useState } from "react";
import { usePathname, useRouter } from "next/navigation";
import { usePlayer } from "@/components/player/player-provider";
import { OptionsButton } from "@/components/safety/options-button";
import { ReportSheet } from "@/components/safety/report-sheet";

type Props = {
  trackId: string;
  title: string;
  /** artists.id: the artist who made it, and who "Also block" blocks. */
  artistId: string;
  artistName: string;
};

/**
 * The ⋯ on a track row, which opens "Report <track>".
 *
 * It opens the report sheet directly, with no options sheet in front: a track has
 * only one thing to do from here (blocking the artist is on their page, and the
 * sheet's own checkbox covers doing both at once), and a sheet of one row is a
 * tap to reach a tap.
 *
 * Not drawn on your own tracks: the database refuses it (P0054), and a button
 * that can only fail is worse than none. The member's id arrives from the player
 * provider a moment after the page does, so it is also not drawn until it is
 * known, and the ⋯ appears rather than appearing and vanishing.
 *
 * When the report also blocks the artist their tracks are gone from this member's
 * Ohun, so the player forgets them and the page is re-read: the feed without the
 * track, or the feed itself if this member is on the artist's page.
 */
export function TrackReportButton({
  trackId,
  title,
  artistId,
  artistName,
}: Props) {
  const router = useRouter();
  const pathname = usePathname();
  const { userId, forgetArtist } = usePlayer();
  const [open, setOpen] = useState(false);

  if (userId === null || userId === artistId) return null;

  return (
    <>
      <OptionsButton
        label={`Report ${title}`}
        onClick={() => setOpen(true)}
        className="-mr-1.5"
      />

      <ReportSheet
        open={open}
        kind="track"
        source="track"
        refId={trackId}
        name={title}
        artistName={artistName}
        onClose={() => setOpen(false)}
        onFinished={({ alsoBlocked }) => {
          setOpen(false);

          if (!alsoBlocked) return;

          forgetArtist(artistId);

          if (pathname.startsWith(`/artists/${artistId}`)) {
            router.replace("/feed");
          } else {
            router.refresh();
          }
        }}
      />
    </>
  );
}
