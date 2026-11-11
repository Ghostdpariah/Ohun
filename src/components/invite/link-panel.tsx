import { CopyAndWhatsApp } from "@/components/share/share-controls";
import type { LinkCounts } from "@/lib/referrals/queries";

/**
 * One member's or artist's link, with its counts and places used.
 *
 * Shared by /invite and the studio's "Invite your fans" card, because the two
 * show the same four numbers and the same two buttons. The only difference is
 * the heading, which the caller supplies.
 *
 * Counts only. Nothing here can show WHO joined, because nothing in the
 * database will tell us: my_member_link() and my_artist_link() return
 * integers, and that is enforced by their return types rather than by this
 * component being careful.
 */
export function LinkPanel({
  link,
  displayUrl,
  url,
  whatsAppUrl,
}: {
  link: LinkCounts;
  /** The same URL without a scheme — "ohun.ng/join/k7p2x9" reads better. */
  displayUrl: string;
  url: string;
  whatsAppUrl: string;
}) {
  const used = Math.min(link.joins, link.max_joins);
  const percent =
    link.max_joins > 0 ? Math.round((used / link.max_joins) * 100) : 0;
  const full = link.joins >= link.max_joins;

  return (
    <>
      <div className="mt-5 rounded-[20px] bg-surface-1 p-4">
        <p className="text-xs font-bold text-muted">Your link</p>
        {/* break-all so a long slug wraps instead of widening the card. */}
        <p className="mt-1 break-all text-lg font-extrabold">{displayUrl}</p>

        {link.active ? (
          <CopyAndWhatsApp url={url} whatsAppUrl={whatsAppUrl} />
        ) : (
          <p className="mt-3 text-[13px] leading-[1.45] text-muted">
            This link is switched off, so it cannot be shared right now.
          </p>
        )}
      </div>

      <div className="mt-3 flex gap-3">
        <Tile value={link.joins} label="joined" />
        <Tile value={link.active_7d} label="active this week" />
      </div>

      <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
        <div className="mb-2 flex justify-between text-sm font-bold">
          <span>Places used</span>
          <span>
            {link.joins} of {link.max_joins}
          </span>
        </div>

        <div
          role="progressbar"
          aria-valuenow={used}
          aria-valuemin={0}
          aria-valuemax={link.max_joins}
          aria-label="Places used"
          className="h-2 overflow-hidden rounded-full bg-surface-3"
        >
          <div
            className="h-2 rounded-full bg-accent-fill"
            style={{ width: `${percent}%` }}
          />
        </div>

        <p className="mt-2.5 text-[13px] leading-[1.45] text-muted">
          {full
            ? "Every place has been used, so this link has stopped working."
            : "Your link stops working when all places are used."}
        </p>
      </div>
    </>
  );
}

function Tile({ value, label }: { value: number; label: string }) {
  return (
    <div className="flex-1 rounded-[20px] bg-surface-1 p-4">
      <p className="text-[30px] font-extrabold leading-none">{value}</p>
      <p className="mt-1.5 text-[13px] text-muted">{label}</p>
    </div>
  );
}
