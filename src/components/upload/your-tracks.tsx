import { Music } from "lucide-react";
import { YourTrackRow } from "@/components/upload/your-track-row";
import type { UploadPageTrack } from "@/lib/tracks/queries";

type YourTracksProps = {
  tracks: UploadPageTrack[];
};

/**
 * The artist's own track list, with a two-step Remove per published track.
 *
 * Removal calls remove_my_track() via a server action — not a client-side
 * RPC — so the page revalidates cleanly after the status change.
 *
 * Removed tracks are listed but greyed out, with no remove button (they are
 * already removed). This matches the RLS policy: the artist can see their own
 * removed tracks (tracks_select_published), but the feed cannot.
 */
export function YourTracks({ tracks }: YourTracksProps) {
  if (tracks.length === 0) {
    return (
      <div className="mt-6">
        <h2 className="text-lg font-extrabold">Your tracks</h2>
        <p className="mt-2 text-sm text-muted">
          You have not published any tracks yet.
        </p>
      </div>
    );
  }

  const published = tracks.filter((t) => t.status === "published");
  const removed = tracks.filter((t) => t.status === "removed");

  return (
    <div className="mt-6">
      <h2 className="text-lg font-extrabold">Your tracks</h2>

      {published.length > 0 ? (
        <ul className="mt-3 space-y-1">
          {published.map((track) => (
            <YourTrackRow
              key={track.id}
              id={track.id}
              title={track.title}
              genre={track.genre}
              plays={track.plays}
              saves={track.saves}
            />
          ))}
        </ul>
      ) : null}

      {removed.length > 0 ? (
        <div className="mt-4">
          <h3 className="text-sm font-bold text-muted">Removed</h3>
          <ul className="mt-2 space-y-1">
            {removed.map((track) => (
              <li
                key={track.id}
                className="flex h-[56px] items-center gap-3 rounded-[14px] px-3 opacity-50"
              >
                <div className="flex size-[40px] shrink-0 items-center justify-center rounded-[8px] bg-surface-2">
                  <Music aria-hidden="true" size={16} className="text-muted" />
                </div>
                <div className="min-w-0 flex-1">
                  <p className="truncate text-[14px] font-bold">{track.title}</p>
                  <p className="truncate text-[12px] text-muted">
                    {track.genre} · {track.plays}{" "}
                    {track.plays === 1 ? "play" : "plays"} · {track.saves}{" "}
                    {track.saves === 1 ? "save" : "saves"} · Removed
                  </p>
                </div>
              </li>
            ))}
          </ul>
        </div>
      ) : null}
    </div>
  );
}
