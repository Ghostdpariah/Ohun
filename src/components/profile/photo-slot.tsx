"use client";

import { useRef, useState } from "react";
import { ImageOff, Plus, X } from "lucide-react";
import { removeSlot, saveSlot } from "@/app/(shell)/profile/slot-actions";
import { VisibilityControl } from "@/components/profile/visibility-control";
import { PRIMARY_SLOT, type SlotPhoto } from "@/lib/profile/photo-slots";
import { preparePhoto, uploadAvatar } from "@/lib/profile/photo-client";
import { cn } from "@/lib/utils";

/**
 * One of the six slots: the picture, the way to replace or remove it, and the
 * visibility control under it.
 *
 * ---- the upload path -----------------------------------------------------
 *
 * preparePhoto -> uploadAvatar -> saveSlot. The file is cropped, resized and
 * encoded in this browser, then uploaded straight to the private avatars
 * bucket with the person's own session, so the bytes never pass through the
 * app server.
 *
 * saveSlot sends the photo's uuid, never a path. set_photo_slot() builds the
 * storage key from the caller's own id (0022), so a client cannot record an
 * object belonging to somebody else even by trying. If the slot was occupied
 * the displaced object is deleted by the action, after the database has
 * stopped pointing at it.
 *
 * ---- what this component may know ----------------------------------------
 *
 * A signed URL and a visibility, and nothing else. The storage path stays on
 * the server; PhotoGrid is where it is dropped.
 */
export function PhotoSlotCard({
  slot,
  photo,
  userId,
}: {
  slot: number;
  /** Null when the slot is empty. */
  photo: SlotPhoto | null;
  userId: string;
}) {
  const inputRef = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // Remembered by value, like Avatar does it: when a new photo arrives the URL
  // differs, the comparison stops matching, and the image is tried again
  // without an effect and without a stale frame.
  const [failedSrc, setFailedSrc] = useState<string | null>(null);

  const url = photo?.url ?? null;
  const showImage = url !== null && failedSrc !== url;
  const isPrimary = slot === PRIMARY_SLOT;

  async function handleFile(file: File) {
    setError(null);
    setBusy(true);

    try {
      const prepared = await preparePhoto(file);
      if (!prepared.ok) {
        setError(prepared.error);
        return;
      }

      const uploaded = await uploadAvatar(userId, prepared.blob);
      if (!uploaded.ok) {
        setError(uploaded.error);
        return;
      }

      const saved = await saveSlot(slot, uploaded.photoId);
      if (!saved.ok) setError(saved.error);
    } catch {
      setError("Something went wrong preparing that photo. Try another one.");
    } finally {
      setBusy(false);
    }
  }

  async function handleRemove() {
    setError(null);
    setBusy(true);
    try {
      const result = await removeSlot(slot);
      if (!result.ok) setError(result.error);
    } finally {
      setBusy(false);
    }
  }

  // Taken down after a report (0030). A frozen slot: nothing here can change it,
  // and the database refuses all of it (P0065), so no control is drawn at all.
  // Rendered before anything that uses the file input, so a removed slot has no
  // way to start an upload.
  if (photo?.takenDown) {
    return (
      <div>
        <div
          role="img"
          aria-label={`Photo ${slot}, removed after a report`}
          className="relative flex aspect-square w-full flex-col items-center justify-center gap-1.5 rounded-[18px] border-2 border-dashed border-danger px-2 text-center"
        >
          <ImageOff
            aria-hidden="true"
            size={22}
            strokeWidth={2}
            className="text-text"
          />
          <span className="text-[12px] font-extrabold leading-[1.25]">
            Removed after a report
          </span>

          {isPrimary ? (
            <span className="pointer-events-none absolute left-2 top-2 rounded-full bg-accent-fill px-2 py-0.5 text-[10px] font-extrabold uppercase tracking-[0.4px] text-on-accent">
              Main
            </span>
          ) : null}
        </div>

        <p className="mt-2 flex h-11 items-center px-1 text-[11px] font-bold text-muted">
          Can’t be changed
        </p>
      </div>
    );
  }

  return (
    <div>
      <div className="relative aspect-square w-full">
        <button
          type="button"
          onClick={() => inputRef.current?.click()}
          disabled={busy}
          aria-label={
            photo ? `Replace photo ${slot}` : `Add photo ${slot}`
          }
          className={cn(
            "absolute inset-0 flex flex-col items-center justify-center gap-1.5",
            "overflow-hidden rounded-[18px] transition-colors",
            photo
              ? "bg-surface-2"
              : "border-2 border-dashed border-border bg-surface-1 hover:bg-surface-2",
          )}
        >
          {showImage ? (
            // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
            <img
              src={url}
              alt=""
              loading="lazy"
              decoding="async"
              onError={() => setFailedSrc(url)}
              className="size-full object-cover"
            />
          ) : photo ? (
            // A photo is recorded but its URL would not load — an expired link
            // on a page left open, or a signing failure. Saying so is better
            // than an empty square that invites a pointless re-upload.
            <>
              <ImageOff
                aria-hidden="true"
                size={22}
                strokeWidth={2}
                className="text-muted"
              />
              <span className="px-2 text-center text-[12px] leading-[1.3] text-muted">
                Reload to see it
              </span>
            </>
          ) : (
            <>
              <Plus
                aria-hidden="true"
                size={24}
                strokeWidth={2.4}
                className="text-accent-text"
              />
              <span className="text-[13px] font-bold text-muted">
                Add photo
              </span>
            </>
          )}
        </button>

        {/* Decorative: slot 1 is the one the artist page and anything else
            showing a single picture reads. Nothing enforces it in the
            database — it is just the first one. */}
        {isPrimary ? (
          <span className="pointer-events-none absolute left-2 top-2 rounded-full bg-accent-fill px-2 py-0.5 text-[10px] font-extrabold uppercase tracking-[0.4px] text-on-accent">
            Main
          </span>
        ) : null}

        {photo && !busy ? (
          <button
            type="button"
            onClick={() => void handleRemove()}
            aria-label={`Remove photo ${slot}`}
            className="absolute -right-1 -top-1 flex size-11 items-center justify-center"
          >
            <span
              aria-hidden="true"
              className="flex size-7 items-center justify-center rounded-full bg-surface-3 text-text shadow-sm transition-colors hover:bg-surface-2"
            >
              <X size={15} strokeWidth={2.6} />
            </span>
          </button>
        ) : null}

        {busy ? (
          <span className="pointer-events-none absolute inset-0 flex items-center justify-center rounded-[18px] bg-surface-1 text-[13px] font-bold text-muted">
            Working…
          </span>
        ) : null}

        <input
          ref={inputRef}
          type="file"
          accept="image/*"
          className="sr-only"
          onChange={(event) => {
            const file = event.target.files?.[0];
            // Reset first, so picking the same file twice still fires change.
            event.target.value = "";
            if (file) void handleFile(file);
          }}
        />
      </div>

      {photo ? (
        <VisibilityControl slot={slot} visibility={photo.visibility} />
      ) : (
        // Holds the row's height so the six tiles stay on an even grid
        // whether or not they are filled.
        <div aria-hidden="true" className="mt-2 h-11" />
      )}

      {error ? (
        <p role="alert" className="mt-1 text-[12px] leading-[1.35] text-danger">
          {error}
        </p>
      ) : null}
    </div>
  );
}
