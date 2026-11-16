/**
 * The brand, as values.
 *
 * Components never use these: they use the semantic tokens in globals.css
 * (bg-accent-fill, text-on-accent), which follow the theme. This file exists for
 * the few places that cannot read a CSS variable because nothing is rendering CSS:
 * the web app manifest, the browser's theme colour, and the Open Graph images,
 * which are drawn by a renderer with no stylesheet.
 *
 * Each value MUST equal its token in src/app/globals.css (design/tokens.css):
 *
 *   WHITE = --bg in light mode                    #ffffff
 *   NAVY  = --on-accent (and --bg in dark mode)   #0b1630
 *   GOLD  = --accent-fill                         #f5b82e
 *   TEXT  = --text in dark mode                   #f4f6fb
 *   MUTED = --muted in dark mode                  #aeb9d3
 *
 * scripts/make-icons.mjs repeats NAVY and GOLD (it is plain JavaScript and cannot
 * import this), so a change here is a change there, and the icons are regenerated.
 */
export const BRAND = {
  white: "#ffffff",
  navy: "#0b1630",
  gold: "#f5b82e",
  text: "#f4f6fb",
  muted: "#aeb9d3",
} as const;

/** The one tagline, as given for the link previews. */
export const TAGLINE = "Music first. Meet people who share your taste. OAU.";

/**
 * The page description. Says what Ohun is without claiming anything the app
 * does not do: members are "invited members", and nothing verifies who is at
 * OAU.
 */
export const DESCRIPTION =
  "Ohun is a campus music app: listen to campus artists, build your taste profile and meet people who share it. A closed beta for invited members at OAU.";
