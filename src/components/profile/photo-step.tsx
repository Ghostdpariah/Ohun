"use client";

import Link from "next/link";
import { useRef, useState } from "react";
import { Camera } from "lucide-react";
import { removeSlot, saveSlot } from "@/app/(shell)/profile/slot-actions";
import { Avatar } from "@/components/avatar";
import { VisibilityControl } from "@/components/profile/visibility-control";
import { Button } from "@/components/ui/button";
import { PRIMARY_SLOT, type SlotPhoto } from "@/lib/profile/photo-slots";
import { preparePhoto, uploadAvatar } from "@/lib/profile/photo-client";

/**
 * The last onboarding screen, and the only optional one.
 *
 * Shown when ?step=photo is on the URL and the two earlier steps are done.
 * Nothing in the app links here except the redirect at the end of TasteStep,
 * so once somebody leaves for /feed the parameter is gone and nothing puts it
 * back. Typing it by hand reopens the screen, which is harmless: it is an
 * uploader with a way out.
 *
 * ---- one slot, the same model as the grid --------------------------------
 *
 * This writes slot 1 through set_photo_slot(), exactly as the profile grid
 * does — onboarding is not a separate photo model, it is the first slot of
 * the same one. Somebody who adds a photo here finds it in slot 1 of the grid
 * with the setting they chose here.
 *
 * preparePhoto -> uploadAvatar -> saveSlot. The file goes straight to the
 * private avatars bucket with the person's own session, and saveSlot sends
 * the photo's uuid; the path is built server-side from the caller's own id.
 * No path reaches this component — the page mints a short-lived signed URL
 * and passes that down, which is the M3c rule and the reason the bucket can
 * stay private.
 *
 * ---- visibility is asked here --------------------------------------------
 *
 * The slot default is 'everyone' (0022), and the control sits under the
 * picture with the same wording the grid uses. A permissive default is only
 * fair if the person sees it at the moment they add the photo, which is this
 * moment.
 */
export function PhotoStep({
  displayName,
  photo,
  userId,
  unavailable = false,
}: {
  displayName: string;
  /** Slot 1, or null when it is empty. */
  photo: SlotPhoto | null;
  userId: string;
  /** True when the photo read failed, so "no photo" is not known to be true. */
  unavailable?: boolean;
}) {
  const inputRef = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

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

      const saved = await saveSlot(PRIMARY_SLOT, uploaded.photoId);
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
      const result = await removeSlot(PRIMARY_SLOT);
      if (!result.ok) setError(result.error);
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="mt-2 rounded-[20px] bg-surface-1 p-4">
      <h2 className="text-lg font-extrabold">Add a photo?</h2>
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        Optional. You choose who can see it, and you can add five more on your
        profile later.
      </p>

      <div className="mt-4 flex flex-col items-center">
        <button
          type="button"
          onClick={() => inputRef.current?.click()}
          disabled={busy}
          aria-label={photo ? "Change your photo" : "Add a photo"}
          className="relative rounded-full disabled:opacity-60"
        >
          <Avatar
            name={displayName}
            src={photo?.url ?? null}
            size={112}
            className="bg-accent-fill text-on-accent"
          />
          {/* Decorative: the button already carries the accessible name. */}
          <span
            aria-hidden="true"
            className="absolute bottom-0 right-0 flex size-9 items-center justify-center rounded-full bg-surface-3 text-text"
          >
            <Camera size={18} strokeWidth={2.2} />
          </span>
        </button>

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

        {busy ? (
          <p className="mt-3 text-[13px] text-muted">Preparing your photo…</p>
        ) : null}

        {error ? (
          <p
            role="alert"
            className="mt-3 text-center text-[13px] leading-[1.4] text-danger"
          >
            {error}
          </p>
        ) : null}

        {unavailable ? (
          <p
            role="alert"
            className="mt-3 text-center text-[13px] leading-[1.4] text-danger"
          >
            We could not check whether you already have a photo. Reload before
            adding one.
          </p>
        ) : null}

        {/* The control only exists once there is a photo to set it on: an
            empty slot has no row and nothing to be visible. */}
        {photo && !busy ? (
          <div className="mt-4 w-full">
            <VisibilityControl
              slot={PRIMARY_SLOT}
              visibility={photo.visibility}
              showHint
            />
          </div>
        ) : null}

        {photo && !busy ? (
          <button
            type="button"
            onClick={() => void handleRemove()}
            className="mt-3 h-11 text-[13px] font-bold text-muted underline-offset-2 hover:underline"
          >
            Remove photo
          </button>
        ) : null}
      </div>

      {/*
        Continue needs a photo; Skip does not. Without that difference the two
        buttons would do the same thing, which is not a choice — it is the
        same button drawn twice.
      */}
      {photo ? (
        <Button asChild size="lg" className="mt-5 w-full">
          <Link href="/feed">Continue</Link>
        </Button>
      ) : (
        <Button size="lg" className="mt-5 w-full" disabled>
          Continue
        </Button>
      )}

      <Link
        href="/feed"
        className="mt-2 flex h-11 w-full items-center justify-center text-sm font-bold text-muted underline-offset-2 hover:underline"
      >
        Skip for now
      </Link>
    </section>
  );
}
