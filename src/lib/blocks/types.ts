/**
 * The shapes the block screens pass around. Client-safe: plain data, no imports
 * from server modules.
 *
 * Nothing here has a field for a profile id. A block is asked for with one of
 * three HANDLES and never a person (docs/DECISIONS.md, Safety (M5), ruling 3):
 * an offer id (the expanded card), a connection id (a Connections row) or an
 * artist id (an artist page, public by design). The list of blocks a member has
 * made is keyed by the BLOCK's own id, which is what undoes it.
 */

/** The three ways in, exactly the values block_member() (0029) accepts. */
export type BlockSource = "offer" | "connection" | "artist";

export type BlockResult =
  | { status: "ok" }
  /**
   * P0050 (the handle no longer points at anybody the caller can block) or
   * P0052 (the block is already lifted). Neither is a failure to tell the member
   * about: what they were looking at is out of date, so the screen quietly
   * refreshes.
   */
  | { status: "gone" }
  /** P0031 or no session: not somebody the app can act for. */
  | { status: "signed_out" }
  | { status: "error" };

/** One block the member made, as my_blocks() (0029) returns it. */
export type BlockedPerson = {
  blockId: string;
  displayName: string;
  /** When the block was made, as an ISO string for timeAgo(). */
  blockedAt: string;
};
