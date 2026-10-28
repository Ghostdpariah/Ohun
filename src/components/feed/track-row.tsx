import { AudioLines, Heart } from "lucide-react";
import { CoverArt } from "@/components/cover-art";
import { formatDuration, type Track } from "@/lib/mock-data";

type TrackRowProps = {
  track: Track;
  /** Highlighted row: accent title plus the now-playing bars. */
  nowPlaying?: boolean;
};

export function TrackRow({ track, nowPlaying = false }: TrackRowProps) {
  return (
    <div
      className={[
        "flex h-[68px] items-center gap-3 rounded-[14px] px-2",
        nowPlaying ? "bg-surface-1" : "",
      ].join(" ")}
    >
      <CoverArt
        palette={track.cover.palette}
        shape={track.cover.shape}
        size={52}
        className="shrink-0"
      />

      <div className="min-w-0 flex-1">
        <p
          className={[
            "truncate text-[15px] font-bold",
            nowPlaying ? "text-accent-text" : "text-text",
          ].join(" ")}
        >
          {track.title}
        </p>
        <p className="mt-0.5 truncate text-[13px] text-muted">
          {track.artist} · {track.genre}
        </p>
      </div>

      {nowPlaying ? (
        <AudioLines
          aria-label="Now playing"
          role="img"
          size={22}
          className="shrink-0 text-accent-text"
        />
      ) : (
        <span className="shrink-0 text-[13px] text-muted">
          {formatDuration(track.durationSeconds)}
        </span>
      )}

      <button
        type="button"
        aria-label={track.saved ? `Unsave ${track.title}` : `Save ${track.title}`}
        aria-pressed={track.saved}
        className="flex size-11 shrink-0 items-center justify-center"
      >
        <Heart
          aria-hidden="true"
          size={22}
          strokeWidth={2}
          className={track.saved ? "fill-saved text-saved" : "text-muted"}
        />
      </button>
    </div>
  );
}
