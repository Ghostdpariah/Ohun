import type { LinkKind } from "@/lib/referrals/constants";

/**
 * The "you're invited by…" card at the top of the join page.
 *
 * No photo, deliberately. The design shows an avatar, and there is no way to
 * supply one: referral_link_status() returns no photo path, and
 * artist_photo_path() (0015) requires is_member() — which a visitor on this
 * page is not. The glyph is a generic silhouette, the same one the design
 * falls back to.
 *
 * `label` is rendered as a JSX text child, which React escapes. That matters:
 * an artist name is checked for length and control characters only (0009), so
 * "<script>" satisfies every constraint in the database. Nothing on this page
 * may put it through dangerouslySetInnerHTML, and the markdown renderer used by
 * /terms escapes before transforming for the same reason.
 */
export function InviterCard({
  label,
  kind,
}: {
  /** "a member" for a member link; the artist or campaign name otherwise. */
  label: string;
  kind: LinkKind | null;
}) {
  return (
    <div className="mt-2 flex items-center gap-3 rounded-[20px] bg-surface-1 p-4">
      <svg
        width="48"
        height="48"
        viewBox="0 0 48 48"
        aria-hidden="true"
        className="shrink-0"
      >
        <circle cx="24" cy="24" r="24" className="fill-accent-fill" />
        <circle cx="24" cy="19" r="7" className="fill-on-accent" />
        <path d="M10 40a14 12 0 0128 0z" className="fill-on-accent" />
      </svg>

      <div className="min-w-0 flex-1">
        <p className="text-[13px] text-muted">You’re invited by</p>
        <div className="mt-0.5 flex items-center gap-2">
          <span className="truncate text-lg font-extrabold">{label}</span>
          {kind === "artist" ? (
            <span className="shrink-0 whitespace-nowrap rounded-full bg-surface-2 px-2.5 py-[3px] text-xs font-bold">
              Artist
            </span>
          ) : null}
        </div>
      </div>
    </div>
  );
}
