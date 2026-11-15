"use client";

import { useState, type ReactNode } from "react";
import { useRouter } from "next/navigation";
import { BlockConfirmSheet } from "@/components/safety/block-confirm-sheet";
import { OptionsButton } from "@/components/safety/options-button";
import { OptionsSheet } from "@/components/safety/options-sheet";
import { ReportSheet } from "@/components/safety/report-sheet";
import { firstName } from "@/lib/blocks/names";

type Props = {
  /**
   * match_decisions.id, from my_connections(): the handle block_member() takes
   * for a connection. Not a profile id; the client never holds one.
   */
  connectionId: string;
  displayName: string;
  /**
   * The row's contents: photo, name, and the handle links. Rendered on the
   * server by the page and passed through as-is, so a handle becomes a plain
   * link there and is never a prop of any client component.
   */
  children: ReactNode;
};

/**
 * One Connections row, with its ⋯ and the two sheets behind it: options, then
 * "Block <name>?".
 *
 * The only client code on the Connections page, and it knows nothing about
 * handles. Once the block is in place the row leaves the list at once, with no
 * reload, and the page is refreshed in the background so the list and the count
 * on Matches agree with the database.
 */
export function ConnectionRow({ connectionId, displayName, children }: Props) {
  const router = useRouter();
  const [stage, setStage] = useState<
    "closed" | "options" | "report" | "confirm"
  >("closed");
  const [gone, setGone] = useState(false);

  if (gone) return null;

  const first = firstName(displayName);

  return (
    <li className="flex items-center gap-3 rounded-[18px] bg-surface-1 p-3">
      {children}

      {/* -mr-2: the row already carries up to two 44px handle buttons, and the
          dots sit in the middle of their 44px target, so pulling it 8px into the
          row's padding gives the name its width back without shrinking the tap. */}
      <OptionsButton
        label={`Options for ${displayName}`}
        onClick={() => setStage("options")}
        className="-mr-2"
      />

      <OptionsSheet
        open={stage === "options"}
        title={displayName}
        onReport={() => setStage("report")}
        reportLabel={`Report ${first}`}
        reportHint={`Tell us something’s wrong. ${first} won’t know it was you.`}
        blockLabel={`Block ${first}`}
        blockHint={`Ends your connection for good. ${first} isn’t told.`}
        onBlock={() => setStage("confirm")}
        onClose={() => setStage("closed")}
      />

      <ReportSheet
        open={stage === "report"}
        kind="person"
        source="connection"
        refId={connectionId}
        name={displayName}
        onClose={() => setStage("closed")}
        onFinished={({ alsoBlocked }) => {
          setStage("closed");

          // Blocking in the same call takes the row out, after "Report sent"
          // has been read.
          if (alsoBlocked) {
            setGone(true);
            router.refresh();
          }
        }}
      />

      <BlockConfirmSheet
        open={stage === "confirm"}
        source="connection"
        refId={connectionId}
        displayName={displayName}
        onClose={() => setStage("closed")}
        onBlocked={() => {
          setStage("closed");
          setGone(true);
          router.refresh();
        }}
      />
    </li>
  );
}
