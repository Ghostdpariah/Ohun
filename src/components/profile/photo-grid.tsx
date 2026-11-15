import { PhotoSlotCard } from "@/components/profile/photo-slot";
import { PHOTO_SLOTS, PHOTO_SLOT_NUMBERS } from "@/lib/profile/photo-slots";
import type { PhotoGrid as PhotoGridData } from "@/lib/profile/photos";

/**
 * The six slots.
 *
 * A server component, and that is the point: this is where the storage path
 * is dropped. my_photos() returns a path per row because the server needs it
 * to sign a URL; only the URL and the visibility go any further. If a path
 * ever reaches a client component, it got past this map.
 *
 * `grid` is null when the read failed. The section says so and the rest of
 * the profile still renders — a photo read that falls over is not a reason to
 * take the screen down, but it is a reason to say something, because an empty
 * grid and a failed one look identical and only one of them means "add a
 * photo".
 */
export function PhotoGrid({
  grid,
  userId,
  isArtist,
}: {
  grid: PhotoGridData | null;
  userId: string;
  isArtist: boolean;
}) {
  if (!grid) {
    return (
      <section className="mt-7">
        <h2 className="text-lg font-extrabold">Your photos</h2>
        <p
          role="alert"
          className="mt-2 rounded-input border border-danger px-4 py-3 text-[13px] leading-[1.45] text-danger"
        >
          We could not load your photos just now. Reload the page to try again.
        </p>
      </section>
    );
  }

  const filled = grid.filter((entry) => entry !== null).length;
  const anyMatchesOnly = grid.some((entry) => entry?.visibility === "matches");

  return (
    <section className="mt-7">
      <div className="flex items-baseline justify-between">
        <h2 className="text-lg font-extrabold">Your photos</h2>
        <span className="text-[13px] text-muted">
          {filled} of {PHOTO_SLOTS}
        </span>
      </div>
      <p className="mt-0.5 text-[13px] leading-[1.45] text-muted">
        The first one is your main photo. Each has its own setting for who can
        see it.
      </p>

      <div className="mt-3 grid grid-cols-2 gap-3">
        {PHOTO_SLOT_NUMBERS.map((slot) => {
          const entry = grid[slot - 1] ?? null;

          return (
            <PhotoSlotCard
              key={slot}
              slot={slot}
              photo={
                entry
                  ? {
                      url: entry.url,
                      visibility: entry.visibility,
                      takenDown: entry.takenDown,
                    }
                  : null
              }
              userId={userId}
            />
          );
        })}
      </div>

      {/* Said once for the whole grid rather than under every tile: six copies
          of the same sentence is noise, and the honest version is long. */}
      {anyMatchesOnly ? (
        <p className="mt-3 text-[13px] leading-[1.45] text-muted">
          “Matches only” means nobody yet — matching lands later, so for now
          those are visible to you alone.
        </p>
      ) : null}

      {isArtist ? (
        <p className="mt-2 text-[13px] leading-[1.45] text-muted">
          As an artist, your main photo is the one your artist page shows. Set
          it to anything but Everyone and the page shows your initial instead.
        </p>
      ) : null}
    </section>
  );
}
