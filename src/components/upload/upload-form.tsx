"use client";

import { useState, useCallback } from "react";
import { Upload } from "lucide-react";
import {
  MAX_PUBLISHED_TRACKS,
  MAX_TRACK_TITLE,
  TRACK_GENRES,
} from "@/lib/tracks/constants";
import { uploadAndPublish, type UploadProgress as Progress } from "@/lib/tracks/upload-client";
import { UploadProgress } from "@/components/upload/upload-progress";
import { useRouter } from "next/navigation";

type FormState =
  | { status: "idle" }
  | { status: "uploading"; progress: Progress }
  | { status: "success" }
  | { status: "error"; message: string };

type UploadFormProps = {
  userId: string;
  artistName: string | null;
  /** Published tracks the artist already has. The limit is 5. */
  publishedCount: number;
};

/**
 * The upload form for artists.
 *
 * The browser uploads directly to Supabase Storage using the artist's session.
 * No server action is involved in the upload. After the uploads, the form
 * calls the publish_track() RPC. On any failure, the uploaded objects are
 * deleted.
 *
 * The submit button is disabled while uploading. Upload progress is shown
 * via the UploadProgress component.
 */
export function UploadForm({
  userId,
  artistName,
  publishedCount,
}: UploadFormProps) {
  const [state, setState] = useState<FormState>({ status: "idle" });
  const [title, setTitle] = useState("");
  const [genre, setGenre] = useState<string>("");
  const [audioFile, setAudioFile] = useState<File | null>(null);
  const [coverFile, setCoverFile] = useState<File | null>(null);
  const [rightsConfirmed, setRightsConfirmed] = useState(false);
  const router = useRouter();

  const isUploading = state.status === "uploading";

  // Checked here as well as in the database. enforce_published_track_limit()
  // is the authority, but by the time it answers the audio and cover are
  // already in the bucket and have to be deleted again. Refusing before the
  // first byte is uploaded costs nothing and leaves no orphans.
  const limitReached = publishedCount >= MAX_PUBLISHED_TRACKS;

  const canSubmit =
    !isUploading &&
    !limitReached &&
    title.trim().length > 0 &&
    title.trim().length <= MAX_TRACK_TITLE &&
    genre !== "" &&
    audioFile !== null &&
    rightsConfirmed;

  const handleSubmit = useCallback(
    async (e: React.FormEvent<HTMLFormElement>) => {
      e.preventDefault();

      if (!canSubmit || !audioFile || limitReached) return;

      setState({
        status: "uploading",
        progress: { fraction: 0, label: "Starting…" },
      });

      const result = await uploadAndPublish(
        {
          title: title.trim(),
          genre,
          audioFile,
          coverFile,
          rightsConfirmed,
        },
        userId,
        (progress) => {
          setState({ status: "uploading", progress });
        },
      );

      if (result.ok) {
        setState({ status: "success" });
        // Revalidate the upload page and feed.
        router.refresh();
      } else {
        setState({ status: "error", message: result.error });
      }
    },
    [canSubmit, audioFile, title, genre, coverFile, rightsConfirmed, userId, router, limitReached],
  );

  if (state.status === "success") {
    return (
      <div className="rounded-card bg-surface-1 p-5">
        <h3 className="text-lg font-extrabold">Track published</h3>
        <p className="mt-1 text-sm text-muted">
          Your track is now live on the feed.
        </p>
        <div className="mt-4 flex gap-3">
          <button
            type="button"
            onClick={() => {
              setTitle("");
              setGenre("");
              setAudioFile(null);
              setCoverFile(null);
              setRightsConfirmed(false);
              setState({ status: "idle" });
              // Reset the file inputs.
              const form = document.getElementById("upload-form") as HTMLFormElement | null;
              form?.reset();
            }}
            className="h-[var(--h-button)] flex-1 rounded-button bg-surface-2 text-sm font-bold text-text"
          >
            Upload another
          </button>
          <a
            href="/feed"
            className="flex h-[var(--h-button)] flex-1 items-center justify-center rounded-button bg-accent-fill text-sm font-extrabold text-on-accent"
          >
            Go to feed
          </a>
        </div>
      </div>
    );
  }

  return (
    <form id="upload-form" onSubmit={handleSubmit} className="space-y-5">
      {state.status === "error" ? (
        <div
          role="alert"
          className="rounded-input border border-danger px-4 py-3"
        >
          <p className="text-[13px] leading-[1.45] text-danger">
            {state.message}
          </p>
        </div>
      ) : null}

      {limitReached ? (
        <div
          role="alert"
          className="rounded-input border border-border bg-surface-1 px-4 py-3"
        >
          <p className="text-[13px] leading-[1.45] text-text">
            You already have {MAX_PUBLISHED_TRACKS} published tracks, which is
            the limit. Remove one below before publishing another.
          </p>
        </div>
      ) : null}

      {/* Title */}
      <div>
        <label
          htmlFor="title"
          className="mb-2 block text-sm font-bold text-text"
        >
          Track title
        </label>
        <input
          id="title"
          type="text"
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          maxLength={MAX_TRACK_TITLE}
          required
          disabled={isUploading}
          placeholder="e.g. Midnight at Moremi"
          className="h-[var(--h-input)] w-full rounded-input border border-border bg-surface-1 px-4 text-[15px] text-text placeholder:text-muted focus:border-accent-text focus:outline-none"
        />
        <p className="mt-1 text-[12px] text-muted">
          {title.length}/{MAX_TRACK_TITLE} characters
        </p>
      </div>

      {/* Genre */}
      <div>
        <label
          htmlFor="genre"
          className="mb-2 block text-sm font-bold text-text"
        >
          Genre
        </label>
        <select
          id="genre"
          value={genre}
          onChange={(e) => setGenre(e.target.value)}
          required
          disabled={isUploading}
          className="h-[var(--h-input)] w-full rounded-input border border-border bg-surface-1 px-4 text-[15px] text-text focus:border-accent-text focus:outline-none"
        >
          <option value="" disabled>
            Pick a genre
          </option>
          {TRACK_GENRES.map((g) => (
            <option key={g} value={g}>
              {g}
            </option>
          ))}
        </select>
      </div>

      {/* Cover (optional) */}
      <div>
        <label
          htmlFor="cover"
          className="mb-2 block text-sm font-bold text-text"
        >
          Cover image <span className="text-muted">(optional)</span>
        </label>
        <input
          id="cover"
          type="file"
          accept="image/*"
          disabled={isUploading}
          onChange={(e) => {
            const file = e.target.files?.[0] ?? null;
            setCoverFile(file);
          }}
          className="block w-full text-[13px] text-muted file:mr-3 file:h-[var(--h-button)] file:rounded-button file:border-0 file:bg-surface-2 file:px-4 file:text-sm file:font-bold file:text-text hover:file:bg-surface-3"
        />
        {coverFile ? (
          <p className="mt-1 text-[12px] text-muted">
            Selected: {coverFile.name}
          </p>
        ) : (
          <p className="mt-1 text-[12px] text-muted">
            Resized to 1024 px and 192 px, converted to WebP.
          </p>
        )}
      </div>

      {/* Audio */}
      <div>
        <label
          htmlFor="audio"
          className="mb-2 block text-sm font-bold text-text"
        >
          Audio file
        </label>
        <input
          id="audio"
          type="file"
          accept=".mp3,.m4a,audio/mpeg,audio/mp4"
          required
          disabled={isUploading}
          onChange={(e) => {
            const file = e.target.files?.[0] ?? null;
            setAudioFile(file);
          }}
          className="block w-full text-[13px] text-muted file:mr-3 file:h-[var(--h-button)] file:rounded-button file:border-0 file:bg-surface-2 file:px-4 file:text-sm file:font-bold file:text-text hover:file:bg-surface-3"
        />
        {audioFile ? (
          <p className="mt-1 text-[12px] text-muted">
            Selected: {audioFile.name} ({(audioFile.size / 1_000_000).toFixed(1)} MB)
          </p>
        ) : (
          <p className="mt-1 text-[12px] text-muted">
            MP3 or M4A, up to 10 MB.
          </p>
        )}
      </div>

      {/* Rights confirmation */}
      <label className="flex items-start gap-3">
        <input
          type="checkbox"
          checked={rightsConfirmed}
          onChange={(e) => setRightsConfirmed(e.target.checked)}
          disabled={isUploading}
          required
          className="mt-1 size-5 shrink-0 accent-[var(--accent-text)]"
        />
        <span className="text-[13px] leading-[1.45] text-text">
          I made this track or have permission to share it.
        </span>
      </label>

      {/* Progress */}
      {state.status === "uploading" ? (
        <UploadProgress fraction={state.progress.fraction} label={state.progress.label} />
      ) : null}

      {/* Submit */}
      <button
        type="submit"
        disabled={!canSubmit}
        className="flex h-[var(--h-button-lg)] w-full items-center justify-center gap-2 rounded-button bg-accent-fill text-sm font-extrabold text-on-accent disabled:opacity-50"
      >
        <Upload aria-hidden="true" size={18} strokeWidth={2} />
        {isUploading
          ? "Uploading…"
          : limitReached
            ? "Track limit reached"
            : "Publish track"}
      </button>

      <p className="text-center text-[12px] text-muted">
        Keep files under 10 MB. You can remove a track any time.
      </p>
    </form>
  );
}
