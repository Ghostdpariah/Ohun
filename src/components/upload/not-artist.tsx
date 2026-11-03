import { Music } from "lucide-react";

/**
 * What non-artists see when they visit /upload.
 *
 * Being an artist is an admin-granted step — there is no client path to it.
 * The page explains this and points back to the feed.
 */
export function NotArtistPage() {
  return (
    <div className="px-5 pb-10">
      <header className="flex h-16 items-center pt-3">
        <h1 className="text-[26px] font-extrabold tracking-[-0.5px]">
          Upload
        </h1>
      </header>

      <div className="mt-8 flex flex-col items-center text-center">
        <div className="flex size-16 items-center justify-center rounded-full bg-surface-2">
          <Music aria-hidden="true" size={32} className="text-muted" />
        </div>

        <h2 className="mt-5 text-lg font-extrabold">
          Uploads are for artists
        </h2>
        <p className="mt-2 max-w-[280px] text-sm leading-[1.45] text-muted">
          Only artists can publish tracks on Ohun. If you make music and want
          to share it, ask an admin to add you as an artist.
        </p>
      </div>
    </div>
  );
}
