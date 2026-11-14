"use client";

import { usePathname } from "next/navigation";
import { BottomNav } from "@/components/bottom-nav";
import { MiniPlayer } from "@/components/player/mini-player";
import { usePlayer } from "@/components/player/player-provider";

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
  const { ambient } = usePlayer();

  if (pathname === "/now-playing") return null;

  return (
    <>
      {/*
        Hidden ONLY while the ambient band owns the player, because the band
        carries its own controls and two players on one screen would be one too
        many. If feed audio was playing when /matches opened, ambient never
        took over, `active` stays false, and the mini-player stays.
      */}
      {ambient.active ? null : <MiniPlayer />}
      <BottomNav />
    </>
  );
}
