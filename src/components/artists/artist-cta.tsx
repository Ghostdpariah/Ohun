import Link from "next/link";
import { ChevronRight, Clock, Mic, Upload } from "lucide-react";
import type { ArtistCta } from "@/lib/artists/cta";

const ICONS = { upload: Upload, become: Mic, pending: Clock } as const;

/** One line under the title on the profile row, per kind. */
const DESCRIPTIONS: Record<ArtistCta["kind"], string> = {
  upload: "Add a song for the campus to hear.",
  become: "Get an upload screen and an artist page people can follow.",
  pending: "Tap to see where it stands.",
};

/**
 * The feed's button: full width, in the feed's own style, in the place "Upload a
 * track" always was. The label can now be long, so the height is a minimum and
 * the text may wrap at 320 px instead of being cut off.
 */
export function ArtistCtaButton({ cta }: { cta: ArtistCta }) {
  const Icon = ICONS[cta.kind];

  return (
    <Link
      href={cta.href}
      className="flex min-h-[var(--h-button)] w-full items-center justify-center gap-2 rounded-button bg-surface-2 px-4 py-2 text-center text-sm font-bold leading-tight text-text transition-colors hover:bg-surface-3"
    >
      <Icon aria-hidden="true" size={18} strokeWidth={2} className="shrink-0" />
      {cta.label}
    </Link>
  );
}

/**
 * The same thing as a row on the profile, in the style of the link cards beside
 * it (Invite friends, How matches reach you): an icon, the label, a line saying
 * what it is, and a chevron.
 */
export function ArtistCtaRow({
  cta,
  className = "",
}: {
  cta: ArtistCta;
  className?: string;
}) {
  const Icon = ICONS[cta.kind];

  return (
    <Link
      href={cta.href}
      className={`flex items-center gap-3 rounded-[20px] bg-surface-1 p-4 transition-colors hover:bg-surface-2 ${className}`}
    >
      <Icon
        aria-hidden="true"
        size={24}
        strokeWidth={2}
        className="shrink-0 text-accent-text"
      />
      <span className="min-w-0 flex-1">
        <span className="block text-[15px] font-extrabold">{cta.label}</span>
        <span className="mt-0.5 block text-[13px] leading-[1.45] text-muted">
          {DESCRIPTIONS[cta.kind]}
        </span>
      </span>
      <ChevronRight aria-hidden="true" size={18} className="shrink-0 text-muted" />
    </Link>
  );
}
