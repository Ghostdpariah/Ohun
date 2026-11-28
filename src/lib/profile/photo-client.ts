"use client";

import { createClient } from "@/lib/supabase/client";
import { AVATAR_BUCKET, avatarPath } from "@/lib/profile/photo-shared";
import {
  drawSquare,
  encodeWebp,
  openImage,
  reportNoCanvas,
} from "@/lib/images/webp";

/**
 * Browser-side photo preparation and upload.
 *
 * Everything here runs in the person's browser, on their file, before anything
 * touches the network: a 15 MB guard, a centre crop, a 512 px resize, and a
 * WebP encode (src/lib/images/webp.ts, which says why that is not as simple as
 * canvas.toBlob). The upload goes straight to storage with the member's own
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

/**
 * What a person sees when the photo is fine but the phone could not turn it into the
 * format the app stores. Never "use another browser": on an iPhone every browser is
 * Safari underneath, so that advice cannot be followed.
 */
export const PHOTO_PREPARE_FAILED =
  "We couldn't prepare that photo on this device. Try a different photo.";

export type PreparedPhoto =
  | { ok: true; blob: Blob }
  | { ok: false; error: string };

/**
 * Centre-crops to a square, resizes to 512, encodes WebP.
 *
 * The picture is opened as an <img> (so its rotation tag is applied) and its
 * temporary URL is kept until the drawing is finished; see src/lib/images/webp.ts.
 */
export async function preparePhoto(file: File): Promise<PreparedPhoto> {
  if (file.size > MAX_SOURCE_BYTES) {
    return {
      ok: false,
      error: "That photo is over 15 MB. Pick a smaller one.",
    };
  }

  const opened = await openImage(file);
  if (!opened) {
    return { ok: false, error: "We could not read that file. Try another photo." };
  }

  try {
    const canvas = drawSquare(opened.img, AVATAR_EDGE);
    if (!canvas) {
      reportNoCanvas("avatar");
      return { ok: false, error: PHOTO_PREPARE_FAILED };
    }

    const encoded = await encodeWebp(canvas, AVATAR_QUALITY, "avatar");
    if (!encoded.ok) return { ok: false, error: PHOTO_PREPARE_FAILED };

    return { ok: true, blob: encoded.blob };
  } finally {
    opened.release();
  }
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
 * RETURNS THE UUID AS WELL AS THE PATH. 0013's set_my_photo() took the whole
 * path; 0022's set_photo_slot() takes the id instead and builds the key from the
 * caller's own id server-side, so the id is what the next step needs. The path
 * is returned too, for the one caller that wants it.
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
