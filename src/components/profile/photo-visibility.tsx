import { setPhotoVisibility } from "@/app/(shell)/profile/actions";
import {
  PHOTO_VISIBILITY_OPTIONS,
  type PhotoVisibility,
} from "@/lib/profile/constants";
import { cn } from "@/lib/utils";

/**
 * Stored only in M2 — nothing reads the value yet. It becomes meaningful when
 * matching and photo display land (M4).
 */
export function PhotoVisibilitySelector({ value }: { value: PhotoVisibility }) {
  return (
    <>
      <h2 className="mt-6 text-lg font-extrabold">Who can see my photo</h2>

      <form
        action={setPhotoVisibility}
        className="mt-3 flex gap-1 rounded-[26px] bg-surface-2 p-1"
      >
        {PHOTO_VISIBILITY_OPTIONS.map((option) => {
          const selected = value === option.value;
          return (
            <button
              key={option.value}
              type="submit"
              name="photo_visibility"
              value={option.value}
              aria-pressed={selected}
              className={cn(
                "h-11 flex-1 rounded-[22px] text-sm transition-colors",
                selected
                  ? "bg-accent-fill font-extrabold text-on-accent"
                  : "bg-transparent font-bold text-text hover:bg-surface-3",
              )}
            >
              {option.label}
            </button>
          );
        })}
      </form>
    </>
  );
}
