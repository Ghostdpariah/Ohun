"use client";

import { createClient } from "@/lib/supabase/client";
import {
  audioContentType,
  audioExtension,
  coverContentType,
  MAX_AUDIO_BYTES,
} from "@/lib/tracks/constants";
import { messageForPublishError } from "@/lib/tracks/errors";
import { generateObjectName, processCover } from "@/lib/tracks/cover";

/**
 * Orchestrates the browser-direct upload sequence:
 *
 *  1. Validate the audio file (extension, size).
 *  2. If a cover was provided, process it to two WebP blobs.
 *  3. Generate object names: `<userId>/<uuid>.<ext>`.
 *  4. Upload each object directly to Supabase Storage with the artist's
 *     session, passing an explicit contentType derived from the extension.
 *  5. Call the publish_track() RPC with the paths.
 *  6. On any failure, delete the objects just uploaded.
 *
 * The Supabase client here is the browser client — it carries the artist's
 * session, so RLS on storage.objects evaluates against auth.uid(). No server
 * action is involved in the upload itself.
 */

export type UploadState = "idle" | "uploading" | "publishing" | "done" | "error";

export type UploadProgress = {
  /** 0..1 — fraction of bytes uploaded across all objects. */
  fraction: number;
  /** Human-readable label for the current phase. */
  label: string;
};

export type PublishParams = {
  title: string;
  genre: string;
  audioFile: File;
  coverFile: File | null;
  rightsConfirmed: boolean;
};

export type UploadResult =
  | { ok: true; trackId: string }
  | { ok: false; error: string };

/**
 * Validates the audio file before any network activity.
 * Returns the contentType and extension, or an error message.
 */
function validateAudio(file: File): {
  ok: true;
  contentType: string;
  ext: string;
} | { ok: false; error: string } {
  if (file.size > MAX_AUDIO_BYTES) {
    return {
      ok: false,
      error: "That audio file is over 10 MB. Use a smaller file.",
    };
  }

  if (file.size === 0) {
    return { ok: false, error: "That audio file is empty." };
  }

  const contentType = audioContentType(file.name);
  if (!contentType) {
    return {
      ok: false,
      error: "Audio must be an MP3 or M4A file.",
    };
  }

  const ext = audioExtension(contentType);
  if (!ext) {
    return { ok: false, error: "Audio must be an MP3 or M4A file." };
  }

  return { ok: true, contentType, ext };
}

/**
 * Uploads a single object to a bucket with progress.
 *
 * The upsert option is false: no UPDATE policy exists on either bucket, and
 * a new upload is always a new name (the object name includes a fresh UUID).
 */
async function uploadObject(
  bucket: string,
  path: string,
  body: Blob,
  contentType: string,
  onProgress: (fraction: number) => void,
): Promise<{ ok: true } | { ok: false; error: string }> {
  const supabase = createClient();

  const { error } = await supabase.storage
    .from(bucket)
    .upload(path, body, {
      contentType,
      upsert: false,
      // @supabase-js supports a progress callback via the cacheControl option,
      // but the simpler approach is to use the XHR-level upload progress.
      // The supabase-js v2 client does not expose per-upload progress directly,
      // so we simulate it with a phased indicator below.
    });

  if (error) {
    return {
      ok: false,
      error: `Upload failed: ${error.message}`,
    };
  }

  onProgress(1);
  return { ok: true };
}

/**
 * Deletes objects that were uploaded but not published. Called when
 * publish_track() rejects the upload, or when any step in between fails.
 *
 * Errors here are swallowed: the objects are orphans either way, and the
 * delete policies (covers_delete_own, audio_delete_own) allow this because
 * no track references them yet.
 */
async function cleanupObjects(paths: { bucket: string; path: string }[]) {
  const supabase = createClient();

  for (const { bucket, path } of paths) {
    try {
      await supabase.storage.from(bucket).remove([path]);
    } catch {
      // Swallow: cleanup is best-effort. The objects are orphans; they take
      // negligible space and cannot be published without publish_track().
    }
  }
}

/**
 * Runs the full upload + publish sequence.
 *
 * onProgress is called with a fraction (0..1) and a label, so the form can
 * show a progress bar and a phase label. The fraction is approximate: the
 * supabase-js v2 client does not expose byte-level upload progress, so we
 * divide the sequence into phases and report each phase as complete.
 *
 * Phases:
 *   0.00 — processing cover
 *   0.15 — uploading audio
 *   0.60 — uploading cover full
 *   0.80 — uploading cover thumb
 *   0.95 — publishing
 *   1.00 — done
 */
export async function uploadAndPublish(
  params: PublishParams,
  userId: string,
  onProgress: (progress: UploadProgress) => void,
): Promise<UploadResult> {
  const uploadedPaths: { bucket: string; path: string }[] = [];

  // --- 1. Validate audio ---
  const audioValid = validateAudio(params.audioFile);
  if (!audioValid.ok) return { ok: false, error: audioValid.error };

  // --- 2. Process cover (if any) ---
  let coverPaths: { full: string; thumb: string } | null = null;
  let coverBlobs: { full: Blob; thumb: Blob } | null = null;

  if (params.coverFile) {
    onProgress({ fraction: 0.05, label: "Processing cover…" });
    const coverResult = await processCover(params.coverFile);
    if (!coverResult.ok) {
      return { ok: false, error: coverResult.error };
    }

    coverPaths = {
      full: generateObjectName(userId, coverResult.cover.fullExt),
      thumb: generateObjectName(userId, coverResult.cover.thumbExt),
    };
    coverBlobs = coverResult.cover;
  }

  // --- 3. Upload audio ---
  onProgress({ fraction: 0.15, label: "Uploading audio…" });
  const audioPath = generateObjectName(userId, audioValid.ext);

  const audioUpload = await uploadObject(
    "audio",
    audioPath,
    params.audioFile,
    audioValid.contentType,
    () => {}, // progress within this phase
  );

  if (!audioUpload.ok) {
    // Nothing uploaded yet to clean up.
    return { ok: false, error: audioUpload.error };
  }
  uploadedPaths.push({ bucket: "audio", path: audioPath });

  // --- 4. Upload covers (if any) ---
  if (coverPaths && coverBlobs) {
    onProgress({ fraction: 0.6, label: "Uploading cover…" });
    const fullUpload = await uploadObject(
      "covers",
      coverPaths.full,
      coverBlobs.full,
      coverContentType(),
      () => {},
    );

    if (!fullUpload.ok) {
      await cleanupObjects(uploadedPaths);
      return { ok: false, error: fullUpload.error };
    }
    uploadedPaths.push({ bucket: "covers", path: coverPaths.full });

    onProgress({ fraction: 0.8, label: "Uploading thumbnail…" });
    const thumbUpload = await uploadObject(
      "covers",
      coverPaths.thumb,
      coverBlobs.thumb,
      coverContentType(),
      () => {},
    );

    if (!thumbUpload.ok) {
      await cleanupObjects(uploadedPaths);
      return { ok: false, error: thumbUpload.error };
    }
    uploadedPaths.push({ bucket: "covers", path: coverPaths.thumb });
  }

  // --- 5. Publish ---
  onProgress({ fraction: 0.95, label: "Publishing…" });
  const supabase = createClient();

  const { data: trackData, error: publishError } = await supabase.rpc(
    "publish_track",
    {
      p_title: params.title,
      p_genre: params.genre,
      p_audio_path: audioPath,
      p_cover_path: coverPaths?.full ?? null,
      p_cover_thumb_path: coverPaths?.thumb ?? null,
      p_rights_confirmed: params.rightsConfirmed,
    },
  );

  if (publishError) {
    // publish_track rejected the upload. Delete the objects so they are not
    // orphaned in the bucket.
    await cleanupObjects(uploadedPaths);
    return {
      ok: false,
      error: messageForPublishError(publishError),
    };
  }

  const trackRow = trackData as { id?: string } | null;
  const trackId = trackRow?.id;

  if (!trackId) {
    // The RPC returned no data but no error either — treat as a failure.
    await cleanupObjects(uploadedPaths);
    return {
      ok: false,
      error: "The track was published but we could not confirm it. Reload the page.",
    };
  }

  onProgress({ fraction: 1, label: "Done" });
  return { ok: true, trackId };
}
