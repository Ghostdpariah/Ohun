import Link from "next/link";
import { ChevronRight } from "lucide-react";
import { Avatar } from "@/components/avatar";

/**
 * An artist in search results: the name, and a link to the artist's page.
 *
 * No photo, on purpose. A photo is gated per viewer (artist_photo_path() asks
 * can_view_photo()) and signing one costs a call each, so twenty rows would be
 * twenty calls for a list where the name is what is being looked for. The gold
 * initial is the same fallback the profile screen uses.
 */
export function ArtistRow({
  artist,
}: {
  artist: { id: string; artist_name: string };
}) {
  return (
    <Link
      href={`/artists/${artist.id}`}
      className="flex h-[68px] w-full items-center gap-3 rounded-[14px] px-2 transition-colors hover:bg-surface-1"
    >
      <Avatar
        name={artist.artist_name}
        size={52}
        className="bg-accent-fill text-on-accent"
      />

      <span className="min-w-0 flex-1">
        <span className="block truncate text-[15px] font-bold text-text">
          {artist.artist_name}
        </span>
        <span className="block text-[13px] text-muted">Artist</span>
      </span>

      <ChevronRight
        aria-hidden="true"
        size={18}
        className="shrink-0 text-muted"
      />
    </Link>
  );
}
