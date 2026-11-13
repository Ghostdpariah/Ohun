# Design reference: campus music app

These HTML files are **visual references**, not code to ship. Open any file in a browser to see the screen (each is 390 px wide, a phone viewport). Rebuild every screen as React components using the tokens in `tokens.css`. Do not copy the inline styles.

## Rules
- Light theme is the default. Dark mode is chosen in Settings (Light / Dark / System). Use semantic tokens everywhere, never raw hex values in components.
- **Accent fill vs accent text are different tokens.** Gold (`--accent-fill`) is only a background on light surfaces, always with `--on-accent` text. In light mode, accent text and icons use `--accent-text` (blue), because gold text on white is unreadable. In dark mode both are gold.
- Font: Plus Jakarta Sans (400, 500, 700, 800).
- Minimum touch target 44 px. Chips 40 px high. Primary buttons 48 to 56 px high.
- The "OAU" label is plain text in a gold pill. Do not use any official OAU logo or crest.
- Cover art and profile photos in the references are placeholders. Show the person's initial when there is no photo.

## Screens (light and dark of each)
| File | Purpose |
|---|---|
| signup-*.html | Invite code plus email, magic-link sign-in, no password |
| feed-*.html | Campus feed: genre chips, new drop, track list, docked mini-player, bottom nav |
| now-playing-*.html | Full-screen player: seek bar, prev / play / next, follow, save, share, queue |
| chart-*.html | Weekly OAU chart with rank movement |
| matches-*.html | Weekly matches with a one-line reason; states: new, request sent, both agreed (reveal WhatsApp) |
| profile-*.html | Taste profile: 3 pinned songs, genres, intents, photo visibility, privacy note |
| artist-upload-*.html | Upload audio (max 10 MB), cover art, title, genre, ownership confirmation |
| report-block-*.html | Bottom sheet: block, or report with a reason |
| settings-*.html | Appearance toggle, privacy rows, terms, sign out |

## Behavior notes
- Matches: "Say hi" sends a request. The other person must accept before any WhatsApp or Instagram handle is revealed.
- The "Meet someone" intent is visible to a person only when they chose it too; "Friends", "Jam partners", "Events" and "Network" are shown freely. It carries a padlock on the chip; the others do not.
- Five intents, pick at most 4, so the chip row shows a "n of 4" count. The profile-*.html screens still draw the old "Open to something more" chip and are stale on this point (it was replaced in 0021). They are stale on photos too: they show one picture and a profile-wide "Who can see my photo" segmented control, where the app now has a six-slot grid with the control under each slot.
- Photo visibility is PER PHOTO, not per profile: six slots, each one "Everyone", "Matches only" or "Hidden", defaulting to "Everyone". The control sits inline under every slot and reads "Visible to: Everyone — change", tapping to cycle. It must never be moved into a menu: the default is open, so the setting being visible is the thing that makes the default fair. PhotoStep in onboarding carries the same control with the same default.
- Deleting a photo leaves its slot empty. Nothing shifts up, so slot 2 stays slot 2.
- Slot 1 is the primary — the nav avatar and the artist page. An artist may restrict it like any other; the artist page then shows their initial.
- Mini-player persists across Feed, Chart, Matches and Profile.
- Audio: artists upload their own tracks, compressed for playback. No cap on how many — 0026 dropped it. 10 MB a file is the only ceiling, so the "3 of 5 tracks" badge in design/screens/artist-upload-*.html is stale and was never built.
