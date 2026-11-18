/**
 * The brand, as values.
 *
 * Components never use the COLOURS here: they use the semantic tokens in globals.css
 * (bg-accent-fill, text-on-accent), which follow the theme. The colours exist for
 * the few places that cannot read a CSS variable because nothing is rendering CSS:
 * the web app manifest, the browser's theme colour, and the Open Graph images,
 * which are drawn by a renderer with no stylesheet. The campus wording below is read
 * by components and metadata alike.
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

/**
 * THE CAMPUS, in one place. Every mention of the university in metadata, link previews,
 * legal text headings and the verification explanation reads from here, so a change of
 * wording (or a second campus) is one edit. Everyday copy keeps the short form: the OAU
 * pill, the OAU verified badge, "OAU Chart", buttons and nav.
 */
export const CAMPUS_FULL = "Obafemi Awolowo University";
export const CAMPUS_SHORT = "OAU";
export const CAMPUS_CITY = "Ile-Ife";

/** The page title the site is known by, and the default <title>. */
export const SITE_TITLE = `Ohun: music and people at ${CAMPUS_FULL}`;

/** The headline on the link-preview picture. */
export const TAGLINE = "Music first. Meet people who share your taste.";

/** The small line under it on the picture. */
export const OG_SMALL_LINE = `${CAMPUS_FULL} \u00b7 Invite only`;

/**
 * The page description. Says what Ohun is and who it is for, and claims nothing about
 * who a member is: nobody here has their identity, enrolment or age verified (CLAUDE.md
 * hard rule 6).
 */
export const DESCRIPTION = `Stream campus artists, follow the weekly chart and meet students who share your music taste. Invite-only at ${CAMPUS_FULL}, ${CAMPUS_CITY}.`;

/**
 * What a /join/<slug> link preview says. Only what an open link already shows anybody:
 * a campaign or member link says it is an invitation, an artist link names the artist
 * (public by design). Never a member's name.
 */
export const JOIN_INVITED_TITLE = "You\u2019re invited to Ohun";
export const JOIN_DESCRIPTION = `${CAMPUS_SHORT}\u2019s music-first community, invite only.`;

export function joinArtistTitle(artistName: string): string {
  return `Join Ohun to hear ${artistName}`;
}
