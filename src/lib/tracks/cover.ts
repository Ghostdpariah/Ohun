"use client";

import {
  COVER_FULL_PX,
  COVER_THUMB_PX,
  MAX_COVER_SOURCE_BYTES,
} from "@/lib/tracks/constants";
import {
  drawSquare,
  encodeWebp,
  openImage,
  reportNoCanvas,
} from "@/lib/images/webp";

/**
 * Browser-side cover processing.
 *
 * The cover is resized to two sizes (1024 px full, 192 px thumbnail) and
 * re-encoded as WebP via a canvas. Re-encoding strips metadata by definition:
 * the canvas only holds pixel data, so EXIF, GPS and colour profiles do not
 * survive. This is the "strip metadata by re-encoding" requirement.
 *
 * Opening the file, the centre crop and the WebP encode are shared with the profile
 * photo (src/lib/images/webp.ts), which also says why a WebP encode can fail on a
 * phone that is working perfectly.
 *
 * A cover that cannot be decoded (corrupt file, unsupported format) is
 * rejected with a plain message.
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
 * The file is fine but this device could not turn it into the format the covers bucket
 * accepts. Never "use another browser": on an iPhone every browser is Safari underneath.
 */
const COVER_PREPARE_ERROR =
  "We couldn't prepare that cover on this device. Try a different image, or publish without a cover.";

/** Good enough for a cover, small enough for the 1 MB bucket limit. */
const COVER_QUALITY = 0.85;

/**
 * Processes a cover File into a full (1024 px) and thumbnail (192 px) WebP
 * pair. Both blobs are re-encoded, so no metadata from the source survives.
 *
 * Square crop, centred: the feed tiles are square, so a non-square cover would
 * letterbox or stretch. The two sizes are encoded one after the other, not together,
 * to keep a phone's memory use down.
 */
export async function processCover(file: File): Promise<CoverResult> {
  // Checked before opening the file, so an enormous one is refused without the
  // browser ever trying to decode it into memory.
  if (file.size > MAX_COVER_SOURCE_BYTES) {
    return { ok: false, error: COVER_TOO_LARGE_ERROR };
  }

  const opened = await openImage(file);
  if (!opened) return { ok: false, error: COVER_DECODE_ERROR };

  try {
    const fullCanvas = drawSquare(opened.img, COVER_FULL_PX);
    if (!fullCanvas) {
      reportNoCanvas("cover_full");
      return { ok: false, error: COVER_PREPARE_ERROR };
    }

    const full = await encodeWebp(fullCanvas, COVER_QUALITY, "cover_full");
    if (!full.ok) return { ok: false, error: COVER_PREPARE_ERROR };

    const thumbCanvas = drawSquare(opened.img, COVER_THUMB_PX);
    if (!thumbCanvas) {
      reportNoCanvas("cover_thumb");
      return { ok: false, error: COVER_PREPARE_ERROR };
    }

    const thumb = await encodeWebp(thumbCanvas, COVER_QUALITY, "cover_thumb");
    if (!thumb.ok) return { ok: false, error: COVER_PREPARE_ERROR };

    return {
      ok: true,
      cover: {
        full: full.blob,
        thumb: thumb.blob,
        fullExt: ".webp",
        thumbExt: ".webp",
      },
    };
  } finally {
    opened.release();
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
