import "server-only";

import { logServerError } from "@/lib/log";
import { createClient } from "@/lib/supabase/server";
import type { BlockedPerson } from "@/lib/blocks/types";

/**
 * The blocks the member has made, for Settings > Blocked people.
 *
 * my_blocks() (0029) lists ONLY blocks the caller made and has not lifted. A
 * block made of the caller is never returned by anything: there is no function
 * to ask, and this file does not try.
 *
 * It returns a name, never a photo or a profile id, on purpose: the screen draws
 * an initial, because blocking hides a person's photos both ways and a list of
 * the people you blocked is the last place they should come back.
 */

export type MyBlocksResult =
  | { status: "ok"; blocks: BlockedPerson[] }
  /** P0031: no profile for this session. The proxy normally catches it first. */
  | { status: "signed_out" }
  | { status: "error"; error: { code: string; message: string } };

type MyBlocksRow = {
  block_id: string;
  display_name: string;
  blocked_at: string;
};

export async function getMyBlocks(): Promise<MyBlocksResult> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_blocks");

  if (error) {
    if (error.code === "P0031" || error.message === "not_a_member") {
      return { status: "signed_out" };
    }

    logServerError("blocks:my_blocks", error);
    return {
      status: "error",
      error: {
        code: error.code ?? "unknown",
        message: error.message ?? "no message",
      },
    };
  }

  const rows = (data ?? []) as MyBlocksRow[];

  return {
    status: "ok",
    blocks: rows.map((row) => ({
      blockId: row.block_id,
      displayName: row.display_name,
      blockedAt: row.blocked_at,
    })),
  };
}
