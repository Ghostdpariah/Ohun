"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { usePlayer } from "@/components/player/player-provider";
import { BlockConfirmSheet } from "@/components/safety/block-confirm-sheet";
import { OptionsButton } from "@/components/safety/options-button";
import { OptionsSheet } from "@/components/safety/options-sheet";
import { ReportSheet } from "@/components/safety/report-sheet";

type Props = {
  /** artists.id: public by design, and the handle block_member() takes. */
  artistId: string;
  artistName: string;
};

/**
 * The artist page's ⋯: options, then "Block <artist>?".
 *
 * A block ends with the member on the feed, not on a page that now 404s for
 * them: the artist is an unreadable row from the moment the block is made
 * (artists_select_members, 0029), so staying would show them an error for
 * something they just did on purpose.
 *
 * The player is told too. The database has deleted the follow and will refuse
 * the artist's tracks, but the provider holds its own copies, so a track of
 * theirs that is playing would carry on, and the next one in the queue would
 * fail to load. forgetArtist() drops the follow, the queued tracks and a
 * playing one.
 */
export function ArtistOptions({ artistId, artistName }: Props) {
  const router = useRouter();
  const { forgetArtist } = usePlayer();
  const [stage, setStage] = useState<
    "closed" | "options" | "report" | "confirm"
  >("closed");

  return (
    <>
      <OptionsButton
        filled
        label={`More options for ${artistName}`}
        onClick={() => setStage("options")}
      />

      <OptionsSheet
        open={stage === "options"}
        title={artistName}
        onReport={() => setStage("report")}
        reportLabel={`Report ${artistName}`}
        reportHint="For a track, use the ⋯ on that track instead."
        blockLabel={`Block ${artistName}`}
        blockHint="Their music and page disappear for you, and you for them. You’ll unfollow."
        onBlock={() => setStage("confirm")}
        onClose={() => setStage("closed")}
      />

      <ReportSheet
        open={stage === "report"}
        kind="person"
        source="artist"
        refId={artistId}
        name={artistName}
        onClose={() => setStage("closed")}
        onFinished={({ alsoBlocked }) => {
          setStage("closed");

          // The same ending as a block: the artist is gone from this member's
          // Ohun, so the page they are on would 404 under them.
          if (alsoBlocked) {
            forgetArtist(artistId);
            router.replace("/feed");
          }
        }}
      />

      <BlockConfirmSheet
        open={stage === "confirm"}
        source="artist"
        refId={artistId}
        displayName={artistName}
        onClose={() => setStage("closed")}
        onBlocked={() => {
          setStage("closed");
          forgetArtist(artistId);
          router.replace("/feed");
        }}
      />
    </>
  );
}
