"use client";

import { reportClientFailure } from "@/lib/monitoring/report";

/**
 * Browser-side image preparation shared by the profile photo and the track cover:
 * open a File as an image, draw a centred square at a given size, encode it as WebP.
 *
 * Why it is one module. The two screens used to carry their own copies, and both
 * carried the same two mistakes, which only an iPhone shows:
 *
 *   1. canvas.toBlob(cb, "image/webp") is a REQUEST. Safari cannot encode WebP from a
 *      canvas (caniuse lists it as unsupported through Safari 26) and hands back a PNG,
 *      and every browser on an iPhone is Safari underneath, Chrome included. The old
 *      error said "Use Chrome", which on an iPhone is no help at all, and every photo
 *      and cover from an iPhone failed. The buckets take image/webp only (0010, 0013,
 *      0022), so a PNG cannot be uploaded in its place; a WebAssembly encoder does the
 *      job where the browser cannot (encodeInWasm below).
 *
 *   2. createImageBitmap(file) is not reliable about the photo's rotation tag across
 *      Safari versions, and a phone photo is stored sideways with a tag that says which
 *      way up it is. An <img> element applies the tag everywhere, and drawImage() on it
 *      draws the upright picture. The URL it was loaded from is also kept until the
 *      drawing is done: Safari can drop a decoded image under memory pressure and
 *      reload it from the URL, and a revoked URL gives a blank square.
 *
 * Nothing here talks to the network. A failure that is not the person's file (a canvas
 * that will not draw, an encoder that returns the wrong type) is reported to Sentry with
 * a fixed reason, because the person only sees "could not prepare" and there is no
 * other way to find out which phone it was.
 */

export type OpenedImage = {
  img: HTMLImageElement;
  /** Frees the file's temporary URL. Call it when every drawing is done, not before. */
  release: () => void;
};

/** How long a file may take to open before it is treated as unreadable. */
const OPEN_TIMEOUT_MS = 30_000;

/**
 * Opens a File as an image, or returns null when it cannot be read (not an image, a
 * corrupt file, a format this browser cannot show, a 0x0 picture, or no answer within
 * 30 seconds, which would otherwise leave a spinner on screen for good).
 */
export function openImage(file: File): Promise<OpenedImage | null> {
  return new Promise((resolve) => {
    const url = URL.createObjectURL(file);
    const img = new Image();
    const release = () => URL.revokeObjectURL(url);

    const timer = window.setTimeout(() => {
      img.onload = null;
      img.onerror = null;
      release();
      resolve(null);
    }, OPEN_TIMEOUT_MS);

    img.onload = () => {
      window.clearTimeout(timer);

      if (img.naturalWidth === 0 || img.naturalHeight === 0) {
        release();
        resolve(null);
        return;
      }

      resolve({ img, release });
    };

    img.onerror = () => {
      window.clearTimeout(timer);
      release();
      resolve(null);
    };

    img.src = url;
  });
}

/**
 * Draws the middle square of the image into a new canvas, `edge` pixels on a side.
 * Null when the browser will not give out a 2D context (it happens on a phone that is
 * short of memory).
 */
export function drawSquare(
  img: HTMLImageElement,
  edge: number,
): HTMLCanvasElement | null {
  const canvas = document.createElement("canvas");
  canvas.width = edge;
  canvas.height = edge;

  const context = canvas.getContext("2d");
  if (!context) return null;

  const side = Math.min(img.naturalWidth, img.naturalHeight);

  context.imageSmoothingQuality = "high";
  context.drawImage(
    img,
    (img.naturalWidth - side) / 2,
    (img.naturalHeight - side) / 2,
    side,
    side,
    0,
    0,
    edge,
    edge,
  );

  return canvas;
}

/** Where an image is being prepared, as a Sentry tag. */
export type ImageUse = "avatar" | "cover_full" | "cover_thumb";

export type EncodedWebp = { ok: true; blob: Blob } | { ok: false };

/**
 * Whether this browser can encode WebP from a canvas at all. Asked once, with a one
 * pixel canvas: toDataURL answers "data:image/png" when the type is not supported, which
 * is how a browser without it says so. Saves a phone that cannot from encoding a whole
 * picture as a PNG only to throw it away.
 */
let nativeSupport: boolean | undefined;

function canEncodeNatively(): boolean {
  if (nativeSupport === undefined) {
    try {
      const probe = document.createElement("canvas");
      probe.width = 1;
      probe.height = 1;
      nativeSupport = probe.toDataURL("image/webp").startsWith("data:image/webp");
    } catch {
      nativeSupport = false;
    }
  }

  return nativeSupport;
}

/** RIFF....WEBP: the first twelve bytes of every WebP file. */
function looksLikeWebp(bytes: ArrayBuffer): boolean {
  if (bytes.byteLength < 12) return false;
  const head = new Uint8Array(bytes, 0, 12);
  const text = String.fromCharCode(...head);
  return text.startsWith("RIFF") && text.slice(8, 12) === "WEBP";
}

/**
 * The fallback for a browser that cannot encode WebP itself (every iPhone): an encoder
 * compiled to WebAssembly (@jsquash/webp, the libwebp from Google's Squoosh app). It is
 * imported here and nowhere else, so the roughly 300 KB of it is downloaded only by a
 * phone that needs it, the first time it adds a picture. It runs in the page on the
 * pixels already drawn, so the picture still never leaves the phone to be converted.
 *
 * Null when the encoder produced something that is not a WebP.
 */
async function encodeInWasm(
  canvas: HTMLCanvasElement,
  quality: number,
): Promise<Blob | null> {
  const context = canvas.getContext("2d");
  if (!context) return null;

  const pixels = context.getImageData(0, 0, canvas.width, canvas.height);
  const { default: encode } = await import("@jsquash/webp/encode.js");
  const bytes = await encode(pixels, { quality: Math.round(quality * 100) });

  return looksLikeWebp(bytes) ? new Blob([bytes], { type: "image/webp" }) : null;
}

/**
 * Encodes a canvas as WebP, and checks that it really is one.
 *
 * `quality` is 0 to 1, as canvas.toBlob() takes it. The browser's own encoder is used
 * when it has one (Chrome, Firefox, Edge, Android); otherwise the WebAssembly one.
 */
export async function encodeWebp(
  canvas: HTMLCanvasElement,
  quality: number,
  use: ImageUse,
): Promise<EncodedWebp> {
  const native = canEncodeNatively();

  if (native) {
    const blob = await new Promise<Blob | null>((resolve) => {
      try {
        canvas.toBlob(resolve, "image/webp", quality);
      } catch {
        resolve(null);
      }
    });

    // The type check is the point: a browser that cannot encode WebP answers with a PNG.
    if (blob && blob.type === "image/webp") return { ok: true, blob };
  }

  let got: "wasm_error" | "wasm_not_webp";

  try {
    const blob = await encodeInWasm(canvas, quality);
    if (blob) return { ok: true, blob };
    got = "wasm_not_webp";
  } catch {
    // The encoder could not be downloaded (no signal, an old browser without
    // WebAssembly) or ran out of memory. Not the person's picture.
    got = "wasm_error";
  }

  reportClientFailure({
    message: "Image could not be encoded as WebP",
    tags: { use, got, native: native ? "yes" : "no" },
    fingerprint: ["image-webp-encode", use, got],
  });

  return { ok: false };
}

/** Reports a canvas that could not be created (drawSquare returned null). */
export function reportNoCanvas(use: ImageUse): void {
  reportClientFailure({
    message: "Image could not be drawn",
    tags: { use, got: "no_canvas" },
    fingerprint: ["image-webp-encode", use, "no_canvas"],
  });
}
