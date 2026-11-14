import Link from "next/link";
import { ShieldCheck } from "lucide-react";
import { SLOT_VISIBILITY_LABELS } from "@/lib/profile/photo-slots";
import type { SlotVisibility } from "@/lib/profile/photo-slots";

/** A photo as this screen needs it: a URL and a setting, never a path. */
export type NoPhotoSlot = {
  url: string | null;
  visibility: SlotVisibility;
} | null;

/**
 * Browsing needs a photo set to Everyone.
 *
 * Reciprocity: somebody looking at other people's faces while showing none is
 * the asymmetry this exists to prevent, and it is also what gets profiles
 * finished. The requirement is "everyone" and not "any photo" because that is
 * the visibility a stranger can actually see: a card built from a Matches-only
 * photo would have nothing on it.
 *
 * It shows the member their own first slots with the setting on each, so the
 * fix is visible — usually one photo that needs switching to Everyone — and
 * sends them to the grid where the control lives.
 */
export function NoPhotoState({ slots }: { slots: NoPhotoSlot[] }) {
  const photos = slots.filter((slot) => slot !== null);

  return (
    <>
      <div className="mt-7 rounded-3xl bg-surface-1 px-5 py-[22px]">
        <h2 className="text-[22px] font-extrabold leading-tight">
          Add a photo everyone can see to start matching
        </h2>
        <p className="mt-2.5 text-sm leading-[1.5] text-muted">
          Every card in Matches leads with a photo, so yours needs one too. At
          least one of your photos has to be set to Everyone.
        </p>

        <ul aria-label="Your photos" className="mt-[18px] flex justify-between">
          {slots.map((slot, index) => (
            <li key={index} className="h-[124px] w-[100px]">
              {slot ? (
                <div className="relative size-full overflow-hidden rounded-[14px] bg-surface-2">
                  {slot.url ? (
                    // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
                    <img
                      src={slot.url}
                      alt={`Your photo ${index + 1}, set to ${SLOT_VISIBILITY_LABELS[slot.visibility]}`}
                      className="size-full object-cover"
                    />
                  ) : null}
                  <span className="absolute bottom-1.5 left-1.5 rounded-full bg-bg px-2 py-[3px] text-[11px] font-extrabold text-text">
                    {SLOT_VISIBILITY_LABELS[slot.visibility]}
                  </span>
                </div>
              ) : (
                <div
                  aria-hidden="true"
                  className="size-full rounded-[14px] border-2 border-dashed border-border"
                />
              )}
            </li>
          ))}
        </ul>

        <p className="mt-2.5 text-xs leading-[1.4] text-muted">
          {photos.length === 0
            ? "You have no photos yet. Add one and set it to Everyone."
            : photos.length === 1
              ? `Your one photo is set to ${SLOT_VISIBILITY_LABELS[photos[0].visibility]}. Switch it to Everyone or add another.`
              : "None of your photos is set to Everyone. Switch one, or add another."}
        </p>

        <Link
          href="/profile"
          className="mt-5 flex h-[52px] items-center justify-center rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent"
        >
          Go to your photos
        </Link>
      </div>

      <p className="mx-1 mt-[18px] flex gap-2.5 text-[13px] leading-[1.45] text-muted">
        <ShieldCheck
          aria-hidden="true"
          size={20}
          strokeWidth={2}
          className="shrink-0 text-accent-text"
        />
        Photos set to Matches still stay hidden until you and someone both say
        hi.
      </p>
    </>
  );
}
