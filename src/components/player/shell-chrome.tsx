"use client";

import { usePathname } from "next/navigation";
import { BottomNav } from "@/components/bottom-nav";
import { MiniPlayer } from "@/components/player/mini-player";

/**
 * The chrome that frames every tab: the docked mini-player and the bottom nav.
 *
 * It is a client component only because it reads the pathname. Now Playing is
 * a full-screen route, so the chrome steps aside there — the design has no nav
 * and no mini-player, and leaving them would cover the controls.
 *
 * The audio element is NOT here. It lives in the provider, one level up, which
 * is what keeps playback running when this chrome unmounts.
 */
export function ShellChrome() {
  const pathname = usePathname();

  if (pathname === "/now-playing") return null;

  return (
    <>
      <MiniPlayer />
      <BottomNav />
    </>
  );
}
