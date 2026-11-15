"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { usePlayer } from "@/components/player/player-provider";
import { BlockConfirmSheet } from "@/components/safety/block-confirm-sheet";
import { OptionsButton } from "@/components/safety/options-button";
import { OptionsSheet } from "@/components/safety/options-sheet";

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
  const [stage, setStage] = useState<"closed" | "options" | "confirm">(
    "closed",
  );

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
        blockLabel={`Block ${artistName}`}
        blockHint="Their music and page disappear for you, and you for them. You’ll unfollow."
        onBlock={() => setStage("confirm")}
        onClose={() => setStage("closed")}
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
