"use client";

import { useActionState, useEffect, useState } from "react";
import { Plus, Repeat } from "lucide-react";
import {
  addPinnedSong,
  removePinnedSong,
  replacePinnedSong,
  type FormState,
} from "@/app/(shell)/profile/actions";
import { CoverArt, type CoverPalette, type CoverShape } from "@/components/cover-art";
import { SongSearch } from "@/components/profile/song-search";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { MAX_PINNED_SONGS, MAX_SONG_FIELD } from "@/lib/profile/constants";

type PinnedSongView = {
  id: string;
  position: number;
  title: string;
  artist: string;
};

/** Matches the reference: blue circle, amber triangle, teal arc. */
const COVERS: { palette: CoverPalette; shape: CoverShape }[] = [
  { palette: "blue", shape: "circle" },
  { palette: "amber", shape: "triangle" },
  { palette: "teal", shape: "arc" },
];

const INITIAL: FormState = { status: "idle" };

type Editor =
  | { mode: "add" }
  | { mode: "replace"; position: number }
  | null;

export function PinnedSongs({ songs }: { songs: PinnedSongView[] }) {
  const [editor, setEditor] = useState<Editor>(null);
  const close = () => setEditor(null);

  return (
    <div className="mt-3 flex flex-col gap-2">
      {songs.map((song) => {
        const cover = COVERS[(song.position - 1) % COVERS.length];

        if (editor?.mode === "replace" && editor.position === song.position) {
          return (
            <SongForm
              key={song.id}
              mode="replace"
              position={song.position}
              initial={song}
              onDone={close}
            />
          );
        }

        return (
          <div
            key={song.id}
            className="flex h-16 items-center gap-3 rounded-[14px] bg-surface-1 px-2"
          >
            <CoverArt
              palette={cover.palette}
              shape={cover.shape}
              size={48}
              className="shrink-0"
            />

            <div className="min-w-0 flex-1">
              <p className="truncate text-[15px] font-bold">{song.title}</p>
              <p className="mt-0.5 truncate text-[13px] text-muted">
                {song.artist}
              </p>
            </div>

            <button
              type="button"
              aria-label={`Replace ${song.title}`}
              onClick={() => setEditor({ mode: "replace", position: song.position })}
              className="flex size-11 shrink-0 items-center justify-center text-muted transition-colors hover:text-text"
            >
              <Repeat aria-hidden="true" size={22} strokeWidth={2} />
            </button>
          </div>
        );
      })}

      {songs.length < MAX_PINNED_SONGS ? (
        editor?.mode === "add" ? (
          <SongForm mode="add" onDone={close} />
        ) : (
          <button
            type="button"
            onClick={() => setEditor({ mode: "add" })}
            className="flex h-16 items-center gap-3 rounded-[14px] bg-surface-1 px-2 text-left transition-colors hover:bg-surface-2"
          >
            <span className="flex size-12 shrink-0 items-center justify-center rounded-[10px] bg-surface-2 text-muted">
              <Plus aria-hidden="true" size={22} strokeWidth={2} />
            </span>
            <span className="min-w-0 flex-1">
              <span className="block text-[15px] font-bold">Add a song</span>
              <span className="mt-0.5 block text-[13px] text-muted">
                Title and artist
              </span>
            </span>
          </button>
        )
      ) : null}
    </div>
  );
}

function SongForm({
  mode,
  position,
  initial,
  onDone,
}: {
  mode: "add" | "replace";
  position?: number;
  initial?: PinnedSongView;
  onDone: () => void;
}) {
  const action = mode === "add" ? addPinnedSong : replacePinnedSong;
  const [state, formAction, pending] = useActionState(action, INITIAL);
  const [entry, setEntry] = useState<"search" | "manual">("search");

  useEffect(() => {
    if (state.status === "saved") onDone();
  }, [state, onDone]);

  const suffix = position ?? "new";
  const error = state.status === "error" ? state.message : null;

  // Both flows start at search. "Can't find it? Type it in" swaps in the manual
  // form, which is the only place source='manual' is submitted.
  if (entry === "search") {
    return (
      <div className="rounded-[14px] bg-surface-1 p-3">
        <SongSearch
          formAction={formAction}
          position={position}
          disabled={pending}
          onTypeManually={() => setEntry("manual")}
        />

        {error ? (
          <p role="alert" className="mt-2 text-[13px] leading-[1.4] text-danger">
            {error}
          </p>
        ) : null}

        <div className="mt-2">
          <Button
            type="button"
            size="sm"
            variant="ghost"
            onClick={onDone}
            disabled={pending}
          >
            Cancel
          </Button>
        </div>
      </div>
    );
  }

  return (
    <form action={formAction} className="rounded-[14px] bg-surface-1 p-3">
      {position ? <input type="hidden" name="position" value={position} /> : null}
      <input type="hidden" name="source" value="manual" />

      <label htmlFor={`song-title-${suffix}`} className="sr-only">
        Song
      </label>
      <Input
        id={`song-title-${suffix}`}
        name="title"
        defaultValue={initial?.title}
        placeholder="Song title"
        maxLength={MAX_SONG_FIELD}
        className="h-11 text-[15px] font-bold"
      />

      <label htmlFor={`song-artist-${suffix}`} className="sr-only">
        Artist
      </label>
      <Input
        id={`song-artist-${suffix}`}
        name="artist"
        defaultValue={initial?.artist}
        placeholder="Artist"
        maxLength={MAX_SONG_FIELD}
        className="mt-2 h-11 text-[15px]"
      />

      {error ? (
        <p className="mt-2 text-[13px] leading-[1.4] text-danger">{error}</p>
      ) : null}

      <div className="mt-2 flex flex-wrap gap-2">
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>

        {mode === "replace" ? (
          <Button
            type="submit"
            size="sm"
            variant="ghost"
            formAction={removePinnedSong}
            disabled={pending}
          >
            Remove
          </Button>
        ) : null}

        <Button
          type="button"
          size="sm"
          variant="ghost"
          onClick={onDone}
          disabled={pending}
        >
          Cancel
        </Button>
      </div>
    </form>
  );
}
