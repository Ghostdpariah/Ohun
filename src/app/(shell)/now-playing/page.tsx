import type { Metadata } from "next";
import { NowPlaying } from "@/components/player/now-playing";

export const metadata: Metadata = {
  title: "Now playing · Ohun",
};

/**
 * The Now Playing route.
 *
 * A route rather than an overlay so the phone's back gesture closes it, which
 * is what a full-screen sheet is expected to do. The provider lives in the
 * shell layout above this page, so arriving here does not touch the audio
 * element — the track keeps playing across the navigation.
 */
export default function NowPlayingPage() {
  return <NowPlaying />;
}
