"use client";

import { createClient } from "@/lib/supabase/client";
import { AVATAR_BUCKET, avatarPath } from "@/lib/profile/photo-shared";

/**
 * Browser-side photo preparation and upload.
 *
 * Everything here runs in the person's browser, on their file, before anything
 * touches the network: a 15 MB guard, a centre crop, a 512 px resize, and a
 * WebP encode. The upload goes straight to storage with the member's own
 * session, so the bytes never pass through the app server.
 *
 * The 1 MB bucket limit is not the same check. This one refuses a huge source
 * file before decoding it, which is the only point where refusing is cheap —
 * decoding a 40 MP image on a phone to then reject it would freeze the tab.
 */

/** Refused before decode. The bucket's own limit applies after encoding. */
export const MAX_SOURCE_BYTES = 15 * 1024 * 1024;
export const AVATAR_EDGE = 512;
export const AVATAR_QUALITY = 0.85;

export const BROWSER_CANNOT_PREPARE =
  "Your browser cannot prepare photos. Use Chrome.";

export type PreparedPhoto =
  | { ok: true; blob: Blob }
  | { ok: false; error: string };

/**
 * Centre-crops to a square, resizes to 512, encodes WebP.
 *
 * toBlob() silently falls back to PNG when the browser does not support the
 * requested type — that is the failure this checks for, because a PNG would be
 * refused by the bucket and the person would get a confusing storage error
 * instead of being told their browser cannot do it.
 */
export async function preparePhoto(file: File): Promise<PreparedPhoto> {
  if (file.size > MAX_SOURCE_BYTES) {
    return {
      ok: false,
      error: "That photo is over 15 MB. Pick a smaller one.",
    };
  }

  let bitmap: ImageBitmap;
  try {
    bitmap = await createImageBitmap(file);
  } catch {
    return { ok: false, error: "We could not read that file. Try another photo." };
  }

  const edge = Math.min(bitmap.width, bitmap.height);
  const sx = (bitmap.width - edge) / 2;
  const sy = (bitmap.height - edge) / 2;

  const canvas = document.createElement("canvas");
  canvas.width = AVATAR_EDGE;
  canvas.height = AVATAR_EDGE;

  const context = canvas.getContext("2d");
  if (!context) {
    bitmap.close();
    return { ok: false, error: BROWSER_CANNOT_PREPARE };
  }

  context.imageSmoothingQuality = "high";
  context.drawImage(
    bitmap,
    sx,
    sy,
    edge,
    edge,
    0,
    0,
    AVATAR_EDGE,
    AVATAR_EDGE,
  );
  bitmap.close();

  const blob = await new Promise<Blob | null>((resolve) => {
    canvas.toBlob(resolve, "image/webp", AVATAR_QUALITY);
  });

  // The type check is the point, not a formality: see the note above.
  if (!blob || blob.type !== "image/webp") {
    return { ok: false, error: BROWSER_CANNOT_PREPARE };
  }

  return { ok: true, blob };
}

export type UploadedPhoto =
  | { ok: true; path: string; photoId: string }
  | { ok: false; error: string };

/**
 * Uploads to <user id>/<uuid>.webp.
 *
 * upsert is false on purpose: a uuid collision should fail loudly rather than
 * overwrite a photo someone is already using. The bucket has no UPDATE policy,
 * so an overwrite would be refused anyway.
 *
 * RETURNS THE UUID AS WELL AS THE PATH. It has always minted one; it just did
 * not hand it back, because 0013's set_my_photo() took the whole path. 0022's
 * set_photo_slot() takes the id instead and builds the key from the caller's
 * own id server-side, so the id is what the next step needs. The path is still
 * returned for the old pair, which stays until a later cleanup landing.
 */
export async function uploadAvatar(
  userId: string,
  blob: Blob,
): Promise<UploadedPhoto> {
  const supabase = createClient();
  const photoId = crypto.randomUUID();
  const path = avatarPath(userId, photoId);

  const { error } = await supabase.storage
    .from(AVATAR_BUCKET)
    .upload(path, blob, { contentType: "image/webp", upsert: false });

  if (error) {
    return { ok: false, error: "We could not upload that photo. Try again." };
  }

  return { ok: true, path, photoId };
}
