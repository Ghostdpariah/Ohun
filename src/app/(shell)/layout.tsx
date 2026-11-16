import { LogEventOnMount } from "@/components/events/log-event-on-mount";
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
 *
 * It also reports the retention event active_day (0031), once per Lagos day,
 * from here because this layout is the one thing every signed-in tab shares and
 * it stays mounted while the member moves between them. Fire and forget: it
 * renders nothing and cannot block, redirect or show anything.
 *
 * Two boxes, not one. The outer box is the surround: on a phone it is invisible
 * because the column is the viewport, but on a wide screen it is what the app
 * column sits on, so the column reads as a surface with edges rather than as a
 * page that happens to stop. The nav and the mini-player are inside the column,
 * so they end where it ends instead of stretching to the window.
 */
export default function ShellLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <PlayerProvider>
      <LogEventOnMount name="active_day" />
      <div className="flex h-dvh justify-center bg-surface-1">
        <div className="flex h-full w-full max-w-[480px] flex-col bg-bg pt-[env(safe-area-inset-top)]">
          <main className="flex-1 overflow-y-auto overscroll-contain [scrollbar-gutter:stable_both-edges]">
            {children}
          </main>
          <ShellChrome />
        </div>
      </div>
    </PlayerProvider>
  );
}
