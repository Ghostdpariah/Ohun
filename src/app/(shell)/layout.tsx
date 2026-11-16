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
 *
 * THE NAV STAYS PUT, for two separate reasons, and both are needed.
 *
 *   1. The outer box is `fixed inset-0`, pinned to the screen, not a block as
 *      tall as `100dvh` sitting in the document. A document that can scroll can
 *      move a block; it cannot move a fixed layer. The nav is the last child of
 *      a column that fills that layer, so it is always the bottom edge of the
 *      screen and nothing can render below it. On a wide screen "the screen" is
 *      the desktop card (globals.css), which is already `position: relative`,
 *      so from 769 px the layer is `absolute inset-0` inside it instead. (A
 *      fixed layer there would be pinned to the WINDOW, because
 *      `container-type` does not make the card a containing block, and the nav
 *      would hang off the card's bottom edge.)
 *   2. <main>, the one thing that scrolls, is `relative`. Without it, anything
 *      absolutely positioned inside the page that has no positioned ancestor,
 *      which includes every `sr-only` label and file input in a form, is placed
 *      against the DOCUMENT at the spot where it sits in the content. A form
 *      deep in a long page (the pinned songs on /profile) then made the whole
 *      document hundreds of pixels taller than the screen, and dragging past the
 *      end of the page scrolled the document and carried the nav up with it,
 *      leaving a gap below. As a positioned box, <main> keeps those inside its
 *      own scroll area, where they scroll and are clipped with the rest.
 *
 * The content needs no extra bottom padding for the nav: the nav is the next
 * flex child, not an overlay, so <main> ends where the mini-player and nav begin.
 */
export default function ShellLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <PlayerProvider>
      <LogEventOnMount name="active_day" />
      <div className="fixed inset-0 flex justify-center bg-surface-1 min-[769px]:absolute">
        <div className="flex h-full w-full max-w-[480px] flex-col bg-bg pt-[env(safe-area-inset-top)]">
          <main className="relative flex-1 overflow-y-auto overscroll-contain [scrollbar-gutter:stable_both-edges]">
            {children}
          </main>
          <ShellChrome />
        </div>
      </div>
    </PlayerProvider>
  );
}
