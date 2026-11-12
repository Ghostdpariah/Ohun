"use client";

import Link from "next/link";
import { useRef, useState } from "react";
import { Camera } from "lucide-react";
import { clearMyPhoto, setMyPhoto } from "@/app/(shell)/profile/photo-actions";
import { Avatar } from "@/components/avatar";
import { Button } from "@/components/ui/button";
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
 * ---- the upload path is M3c's, unchanged -------------------------------
 *
 * preparePhoto -> uploadAvatar -> setMyPhoto, exactly as IdentityCard does
 * it. The file goes straight to the private avatars bucket with the person's
 * own session, and setMyPhoto records the path; if that fails it has already
 * removed the object it was given, so there is nothing to clean up here.
 *
 * photo_path never reaches this component. The page mints a short-lived
 * signed URL on the server and passes that down, which is the M3c rule and
 * the reason the bucket can stay private.
 *
 * Visibility is not asked here. The column defaults to 'matches' (0006) and
 * this screen does not touch it, so a photo added during onboarding is
 * visible to matches only until the person says otherwise in Settings.
 */
export function PhotoStep({
  displayName,
  photoUrl,
  hasPhoto,
  userId,
}: {
  displayName: string;
  /** A short-lived signed URL, or null when there is no photo yet. */
  photoUrl: string | null;
  hasPhoto: boolean;
  userId: string;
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

      const saved = await setMyPhoto(uploaded.path);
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
      const result = await clearMyPhoto();
      if (!result.ok) setError(result.error);
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="mt-2 rounded-[20px] bg-surface-1 p-4">
      <h2 className="text-lg font-extrabold">Add a photo?</h2>
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        Optional, and only matches can see it until you change that in
        Settings.
      </p>

      <div className="mt-4 flex flex-col items-center">
        <button
          type="button"
          onClick={() => inputRef.current?.click()}
          disabled={busy}
          aria-label={hasPhoto ? "Change your photo" : "Add a photo"}
          className="relative rounded-full disabled:opacity-60"
        >
          <Avatar
            name={displayName}
            src={photoUrl}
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

        {hasPhoto && !busy ? (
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
      {hasPhoto ? (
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
