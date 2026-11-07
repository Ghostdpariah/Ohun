"use client";

import { useActionState, useEffect, useRef, useState } from "react";
import { Camera } from "lucide-react";
import {
  updateDisplayName,
  type FormState,
} from "@/app/(shell)/profile/actions";
import { clearMyPhoto, setMyPhoto } from "@/app/(shell)/profile/photo-actions";
import { Avatar } from "@/components/avatar";
import { VerifiedBadge } from "@/components/profile/verified-badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { MAX_DISPLAY_NAME } from "@/lib/profile/constants";
import { preparePhoto, uploadAvatar } from "@/lib/profile/photo-client";

const INITIAL: FormState = { status: "idle" };

type IdentityCardProps = {
  /** Only ever rendered once the person has chosen this name. */
  displayName: string;
  /** A short-lived signed URL, or null when there is no photo to show. */
  photoUrl: string | null;
  /** True when a path is recorded, even if signing the URL failed. */
  hasPhoto: boolean;
  userId: string;
  /** Drives the line about the picture appearing on the artist page. */
  isArtist: boolean;
};

export function IdentityCard({
  displayName,
  photoUrl,
  hasPhoto,
  userId,
  isArtist,
}: IdentityCardProps) {
  const [editing, setEditing] = useState(false);
  const [state, formAction, pending] = useActionState(
    updateDisplayName,
    INITIAL,
  );

  const inputRef = useRef<HTMLInputElement>(null);
  const [photoBusy, setPhotoBusy] = useState(false);
  const [photoError, setPhotoError] = useState<string | null>(null);

  // Close the editor once the server confirms the new name.
  useEffect(() => {
    if (state.status === "saved") setEditing(false);
  }, [state]);

  /**
   * Pick -> prepare -> upload -> record.
   *
   * The upload goes straight to storage with the person's own session, then
   * setMyPhoto() records the path. If the server action fails it has already
   * removed the object it was given, so there is nothing to clean up here.
   */
  async function handleFile(file: File) {
    setPhotoError(null);
    setPhotoBusy(true);

    try {
      const prepared = await preparePhoto(file);
      if (!prepared.ok) {
        setPhotoError(prepared.error);
        return;
      }

      const uploaded = await uploadAvatar(userId, prepared.blob);
      if (!uploaded.ok) {
        setPhotoError(uploaded.error);
        return;
      }

      const saved = await setMyPhoto(uploaded.path);
      if (!saved.ok) setPhotoError(saved.error);
    } catch {
      setPhotoError("Something went wrong preparing that photo. Try another one.");
    } finally {
      setPhotoBusy(false);
    }
  }

  async function handleRemove() {
    setPhotoError(null);
    setPhotoBusy(true);
    try {
      const result = await clearMyPhoto();
      if (!result.ok) setPhotoError(result.error);
    } finally {
      setPhotoBusy(false);
    }
  }

  return (
    <section className="mt-2 rounded-[20px] bg-surface-1 p-4">
      <div className="flex items-start gap-3.5">
        <button
          type="button"
          onClick={() => inputRef.current?.click()}
          disabled={photoBusy}
          aria-label={hasPhoto ? "Change profile photo" : "Add a profile photo"}
          className="relative shrink-0 rounded-full disabled:opacity-60"
        >
          <Avatar
            name={displayName}
            src={photoUrl}
            size={64}
            className="bg-accent-fill text-on-accent"
          />
          {/* Decorative: the button already carries the accessible name. */}
          <span
            aria-hidden="true"
            className="absolute -bottom-0.5 -right-0.5 flex size-6 items-center justify-center rounded-full bg-surface-3 text-text"
          >
            <Camera size={13} strokeWidth={2.2} />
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

        {editing ? (
          <form action={formAction} className="min-w-0 flex-1">
            <label htmlFor="display_name" className="sr-only">
              Display name
            </label>
            <Input
              id="display_name"
              name="display_name"
              defaultValue={displayName}
              maxLength={MAX_DISPLAY_NAME}
              autoComplete="nickname"
              className="h-11 text-[15px] font-bold"
              aria-invalid={state.status === "error" || undefined}
            />

            {state.status === "error" ? (
              <p
                role="alert"
                className="mt-1.5 text-[13px] leading-[1.4] text-danger"
              >
                {state.message}
              </p>
            ) : null}

            <div className="mt-2 flex gap-2">
              <Button type="submit" size="sm" disabled={pending}>
                {pending ? "Saving…" : "Save"}
              </Button>
              <Button
                type="button"
                size="sm"
                variant="ghost"
                onClick={() => setEditing(false)}
                disabled={pending}
              >
                Cancel
              </Button>
            </div>
          </form>
        ) : (
          <>
            <div className="min-w-0 flex-1">
              <p className="truncate text-lg font-extrabold">{displayName}</p>
              <p className="mt-1 flex items-center gap-1.5 text-[12px] font-extrabold tracking-[0.3px] text-accent-text">
                <VerifiedBadge />
                OAU verified
              </p>
            </div>

            <button
              type="button"
              onClick={() => setEditing(true)}
              className="h-11 shrink-0 rounded-full bg-surface-2 px-4 text-sm font-bold text-text transition-colors hover:bg-surface-3"
            >
              Edit
            </button>
          </>
        )}
      </div>

      {photoBusy ? (
        <p className="mt-2 text-[13px] text-muted">Preparing your photo…</p>
      ) : null}

      {photoError ? (
        <p role="alert" className="mt-2 text-[13px] leading-[1.4] text-danger">
          {photoError}
        </p>
      ) : null}

      {hasPhoto && !photoBusy ? (
        <button
          type="button"
          onClick={() => void handleRemove()}
          className="mt-2 text-[13px] font-bold text-muted underline-offset-2 hover:underline"
        >
          Remove photo
        </button>
      ) : null}

      {isArtist ? (
        <p className="mt-3 text-[13px] leading-[1.4] text-muted">
          As an artist, your picture appears on your artist page.
        </p>
      ) : null}
    </section>
  );
}
