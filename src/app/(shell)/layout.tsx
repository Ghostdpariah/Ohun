import { PlayerProvider } from "@/components/player/player-provider";
import { ShellChrome } from "@/components/player/shell-chrome";

/**
 * The signed-in shell: a scrolling screen area, the persistent mini-player
 * slot above the nav, and the four-tab bottom nav. Every tab lives here so the
 * player survives navigation.
 *
 * The player provider wraps all of it. It owns the single <audio> element, so
 * navigating between tabs — or into Now Playing — never unmounts playback.
 * The chrome inside it hides itself on the Now Playing route.
 */
export default function ShellLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <PlayerProvider>
      <div className="mx-auto flex h-dvh w-full max-w-[430px] flex-col bg-bg">
        <main className="flex-1 overflow-y-auto overscroll-contain">
          {children}
        </main>
        <ShellChrome />
      </div>
    </PlayerProvider>
  );
}
