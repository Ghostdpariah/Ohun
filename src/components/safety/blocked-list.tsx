"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { unblockMember } from "@/lib/blocks/client";
import { initialOf } from "@/lib/blocks/names";

export type BlockedRow = {
  blockId: string;
  displayName: string;
  /** "Blocked 2 days ago", worded on the server so no Intl call runs here. */
  when: string;
};

/**
 * The people the member has blocked, each with Unblock.
 *
 * INITIALS ONLY, never a photo. Blocking hides a person's photos both ways, and
 * the list of people you blocked is the last place one should reappear. The
 * server does not even send a path: my_blocks() returns a name and a time.
 *
 * Unblocking takes the row out at once. The database keeps the block as history
 * and the pair stays out of each other's matches and connections for good, which
 * is what the line above the list says.
 *
 * P0052 (the block was already lifted, in another tab) is not a failure: the row
 * is simply stale, so it goes and the page refreshes quietly. P0031 hands the
 * request back to the proxy with a real navigation.
 */
export function BlockedList({ initial }: { initial: BlockedRow[] }) {
  const router = useRouter();
  const [rows, setRows] = useState(initial);
  const [pending, setPending] = useState<ReadonlySet<string>>(new Set());
  const [failed, setFailed] = useState(false);

  async function unblock(blockId: string) {
    if (pending.has(blockId)) return;

    setFailed(false);
    setPending((current) => new Set(current).add(blockId));

    const result = await unblockMember(blockId);

    setPending((current) => {
      const next = new Set(current);
      next.delete(blockId);
      return next;
    });

    if (result.status === "ok") {
      setRows((current) => current.filter((row) => row.blockId !== blockId));
      return;
    }

    if (result.status === "gone") {
      setRows((current) => current.filter((row) => row.blockId !== blockId));
      router.refresh();
      return;
    }

    if (result.status === "signed_out") {
      window.location.assign(window.location.pathname);
      return;
    }

    setFailed(true);
  }

  if (rows.length === 0) {
    return (
      <div className="mt-4 rounded-[20px] bg-surface-1 p-6">
        <h2 className="text-lg font-extrabold">Nobody blocked</h2>
        <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">
          People you block show up here, so you can undo it.
        </p>
      </div>
    );
  }

  return (
    <>
      <ul className="mt-4 flex flex-col gap-2.5">
        {rows.map((row) => (
          <li
            key={row.blockId}
            className="flex items-center gap-3 rounded-[18px] bg-surface-1 p-3"
          >
            <div
              aria-hidden="true"
              className="flex size-12 shrink-0 items-center justify-center rounded-full bg-accent-fill text-xl font-extrabold text-on-accent"
            >
              {initialOf(row.displayName)}
            </div>

            <div className="min-w-0 flex-1">
              <div className="truncate text-base font-extrabold">
                {row.displayName}
              </div>
              <div className="text-[13px] text-muted">{row.when}</div>
            </div>

            <button
              type="button"
              onClick={() => void unblock(row.blockId)}
              disabled={pending.has(row.blockId)}
              aria-label={`Unblock ${row.displayName}`}
              className="h-11 shrink-0 rounded-full border-2 border-border bg-bg px-4 text-sm font-bold text-text disabled:opacity-60"
            >
              Unblock
            </button>
          </li>
        ))}
      </ul>

      {failed ? (
        <p role="alert" className="mt-3 text-[13px] font-bold text-danger">
          {"That didn’t go through. Try again."}
        </p>
      ) : null}

      <p className="mt-4 text-xs leading-[1.4] text-muted">
        No photos here on purpose: blocking hides them both ways.
      </p>
    </>
  );
}
