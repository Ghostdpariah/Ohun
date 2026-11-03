"use client";

import {
  COVER_FULL_PX,
  COVER_THUMB_PX,
  MAX_COVER_SOURCE_BYTES,
} from "@/lib/tracks/constants";

/**
 * Browser-side cover processing.
 *
 * The cover is resized to two sizes (1024 px full, 192 px thumbnail) and
 * re-encoded as WebP via a canvas. Re-encoding strips metadata by definition:
 * the canvas only holds pixel data, so EXIF, GPS and colour profiles do not
 * survive. This is the "strip metadata by re-encoding" requirement.
 *
 * A cover that cannot be decoded (corrupt file, unsupported format) is
 * rejected — the Image element fires onerror instead of onload, and the
 * promise rejects with a plain message.
 */

export type ProcessedCover = {
  full: Blob;
  thumb: Blob;
  fullExt: ".webp";
  thumbExt: ".webp";
};

export type CoverResult =
  | { ok: true; cover: ProcessedCover }
  | { ok: false; error: string };

const COVER_DECODE_ERROR =
  "That image could not be opened. Try a different file.";

const COVER_TOO_LARGE_ERROR =
  "That image is over 15 MB. Use a smaller file, or publish without a cover.";

/**
 * canvas.toBlob() takes a MIME type as a *request*, not a promise. A browser
 * that cannot encode WebP silently hands back a PNG instead — and the covers
 * bucket only accepts image/webp, so the upload would fail later with a much
 * less useful message. Checking blob.type catches it at the point of failure.
 */
const WEBP_UNSUPPORTED_ERROR =
  "Your browser cannot prepare cover images. Use Chrome, or publish without a cover.";

/**
 * Loads a File into an HTMLImageElement. Rejects on any decode failure,
 * including corrupt data or a non-image file passed to an image input.
 */
function loadImage(file: File): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const url = URL.createObjectURL(file);
    const img = new Image();

    img.onload = () => {
      URL.revokeObjectURL(url);
      resolve(img);
    };

    img.onerror = () => {
      URL.revokeObjectURL(url);
      reject(new Error(COVER_DECODE_ERROR));
    };

    img.src = url;
  });
}

/**
 * Draws an image into a canvas at the given max dimension, preserving aspect
 * ratio (square crop, centered). Returns a WebP Blob.
 *
 * Square crop: the feed tiles are square, so a non-square cover would letterbox
 * or stretch. Center-cropping is the least surprising choice.
 */
async function resizeAndEncode(
  img: HTMLImageElement,
  maxPx: number,
): Promise<Blob> {
  const canvas = document.createElement("canvas");
  canvas.width = maxPx;
  canvas.height = maxPx;

  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("Your browser cannot process images.");

  // Center-crop to a square.
  const sourceSize = Math.min(img.naturalWidth, img.naturalHeight);
  const sourceX = (img.naturalWidth - sourceSize) / 2;
  const sourceY = (img.naturalHeight - sourceSize) / 2;

  ctx.drawImage(
    img,
    sourceX,
    sourceY,
    sourceSize,
    sourceSize,
    0,
    0,
    maxPx,
    maxPx,
  );

  return new Promise<Blob>((resolve, reject) => {
    canvas.toBlob(
      (blob) => {
        if (!blob) {
          reject(new Error("Your browser cannot export cover images."));
          return;
        }

        // The browser may have ignored the "image/webp" request and encoded
        // PNG instead. The bucket would reject that, so refuse it here with
        // an explanation instead of letting the upload fail.
        if (blob.type !== "image/webp") {
          reject(new Error(WEBP_UNSUPPORTED_ERROR));
          return;
        }

        resolve(blob);
      },
      "image/webp",
      0.85, // quality — good enough for a cover, small enough for the 1 MB limit
    );
  });
}

/**
 * Processes a cover File into a full (1024 px) and thumbnail (192 px) WebP
 * pair. Both blobs are re-encoded, so no metadata from the source survives.
 */
export async function processCover(file: File): Promise<CoverResult> {
  // Checked before loadImage(), so an enormous file is refused without the
  // browser ever trying to decode it into memory.
  if (file.size > MAX_COVER_SOURCE_BYTES) {
    return { ok: false, error: COVER_TOO_LARGE_ERROR };
  }

  try {
    const img = await loadImage(file);

    // Reject a 0x0 image — some browsers decode a broken SVG as a 0-size image.
    if (img.naturalWidth === 0 || img.naturalHeight === 0) {
      return { ok: false, error: COVER_DECODE_ERROR };
    }

    const [full, thumb] = await Promise.all([
      resizeAndEncode(img, COVER_FULL_PX),
      resizeAndEncode(img, COVER_THUMB_PX),
    ]);

    return {
      ok: true,
      cover: {
        full,
        thumb,
        fullExt: ".webp",
        thumbExt: ".webp",
      },
    };
  } catch (err) {
    const message =
      err instanceof Error ? err.message : "Could not process that image.";
    return { ok: false, error: message };
  }
}

/**
 * Generates a storage object name: `<userId>/<uuid>.<ext>`.
 *
 * The UUID is generated in the browser via crypto.randomUUID(). The folder is
 * the caller's own user id, which the storage insert policy and publish_track()
 * both verify against auth.uid().
 */
export function generateObjectName(
  userId: string,
  ext: string,
): string {
  const uuid = crypto.randomUUID();
  return `${userId}/${uuid}${ext}`;
}
