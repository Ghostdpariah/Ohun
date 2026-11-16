import type { MetadataRoute } from "next";
import { BRAND, DESCRIPTION } from "@/lib/brand";

/**
 * The web app manifest: what "Add to Home Screen" shows and how the installed app
 * looks. The colours are the brand navy (src/lib/brand.ts), so the splash screen
 * and the system bar match the icon. The icons are in public/, made by
 * scripts/make-icons.mjs.
 *
 * start_url is /feed, the app's real front door, so launching it from the home
 * screen is not a redirect away from `/` first. A signed-out launch is sent to
 * /signup by the proxy like any other request.
 */
export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "Ohun",
    short_name: "Ohun",
    description: DESCRIPTION,
    start_url: "/feed",
    scope: "/",
    display: "standalone",
    orientation: "portrait",
    background_color: BRAND.navy,
    theme_color: BRAND.navy,
    icons: [
      { src: "/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
      { src: "/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
      {
        src: "/icon-maskable-512.png",
        sizes: "512x512",
        type: "image/png",
        purpose: "maskable",
      },
    ],
  };
}
