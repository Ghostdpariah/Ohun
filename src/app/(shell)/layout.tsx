import { BottomNav } from "@/components/bottom-nav";
import { MiniPlayer } from "@/components/mini-player";

/**
 * The signed-in shell: a scrolling screen area, the persistent mini-player
 * slot above the nav, and the four-tab bottom nav. Every tab lives here so the
 * player survives navigation.
 */
export default function ShellLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <div className="mx-auto flex h-dvh w-full max-w-[430px] flex-col bg-bg">
      <main className="flex-1 overflow-y-auto overscroll-contain">
        {children}
      </main>
      <MiniPlayer />
      <BottomNav />
    </div>
  );
}
