"use client";

import { createClient } from "@/lib/supabase/client";
import { UUID_PATTERN } from "@/lib/referrals/constants";
import type { BlockResult, BlockSource } from "@/lib/blocks/types";

/**
 * Blocks and unblocks, from the browser with the member's own session.
 *
 * Like decide_match(), these are small answers, so they are not server actions:
 * a server action would queue behind whatever else the screen is fetching, and
 * the member who has decided to block somebody should not wait behind a photo.
 * The database is the whole rule. Nothing here decides who may block whom.
 *
 * What each code means to the SCREEN, which is all this file maps:
 *   P0050 block_target_not_found   the handle points at nobody the caller can
 *                                  block (an offer that expired, a connection
 *                                  already gone): "gone", refresh quietly
 *   P0052 block_not_found          the block is already lifted: "gone" again
 *   P0031 not_a_member             no profile, no session: "signed_out", and the
 *                                  caller hands the request back to the proxy
 *   P0051 cannot_block_self, 22023 a bug in the caller, since the UI never
 *                                  offers either: a plain "error"
 *
 * "gone" is not an error and must not read like one. A block that was already
 * there is the outcome the member asked for.
 */

type RpcError = { code?: string | null; message?: string | null };

function toResult(error: RpcError): BlockResult {
  const code = error.code ?? "";
  const message = error.message ?? "";

  if (code === "P0050" || message === "block_target_not_found") {
    return { status: "gone" };
  }

  if (code === "P0052" || message === "block_not_found") {
    return { status: "gone" };
  }

  if (code === "P0031" || message === "not_a_member") {
    return { status: "signed_out" };
  }

  return { status: "error" };
}

/**
 * Blocks the person behind a handle. Idempotent in the database: blocking
 * somebody already blocked returns the existing block, so a double tap is fine.
 */
export async function blockMember(
  source: BlockSource,
  ref: string,
): Promise<BlockResult> {
  // A handle is a uuid; anything else never reaches Postgres.
  if (!UUID_PATTERN.test(ref)) return { status: "gone" };

  try {
    const supabase = createClient();
    const { error } = await supabase.rpc("block_member", {
      p_source: source,
      p_ref: ref,
    });

    if (error) return toResult(error);

    return { status: "ok" };
  } catch {
    return { status: "error" };
  }
}

/** Lifts one of the member's own blocks. The row is kept: blocks are history. */
export async function unblockMember(blockId: string): Promise<BlockResult> {
  if (!UUID_PATTERN.test(blockId)) return { status: "gone" };

  try {
    const supabase = createClient();
    const { error } = await supabase.rpc("unblock_member", {
      p_block_id: blockId,
    });

    if (error) return toResult(error);

    return { status: "ok" };
  } catch {
    return { status: "error" };
  }
}
