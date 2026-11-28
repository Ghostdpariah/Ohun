# Design reference: campus music app

These HTML files are **visual references**, not code to ship. Open any file in a browser to see the screen (each is 390 px wide, a phone viewport). Rebuild every screen as React components using the tokens in `tokens.css`. Do not copy the inline styles.

## Rules
- The theme follows the device by default (System). Light, Dark or System is chosen in Settings, and a stored choice always wins. The :root block in tokens.css is the light palette, and is also what paints before the theme script has run. Use semantic tokens everywhere, never raw hex values in components.
- **Accent fill vs accent text are different tokens.** Gold (`--accent-fill`) is only a background on light surfaces, always with `--on-accent` text. In light mode, accent text and icons use `--accent-text` (blue), because gold text on white is unreadable. In dark mode both are gold.
- Font: Plus Jakarta Sans (400, 500, 700, 800).
- Minimum touch target 44 px. Chips 40 px high. Primary buttons 48 to 56 px high.
- **Text fields are 16 px or larger** (`text-base`), inputs, textareas and selects alike. iOS Safari zooms the whole page in when a smaller one takes focus and does not zoom back out. `npm run check:phone` fails the build on it.
- The "OAU" label is plain text in a gold pill. Do not use any official OAU logo or crest.
- Cover art and profile photos in the references are placeholders. Show the person's initial when there is no photo.

## Screens (light and dark of each)
| File | Purpose |
|---|---|
| signup-*.html | Invite code plus email, magic-link sign-in, no password |
| feed-*.html | Campus feed: genre chips, new drop, track list, docked mini-player, bottom nav |
| now-playing-*.html | Full-screen player: seek bar, prev / play / next, follow, save, share, queue |
| chart-*.html | Weekly OAU chart with rank movement |
| matches-*.html | The match stack: ambient music band at the top, a swipeable card with a photo carousel and a music-only reason, ✓ and ✗ buttons, and a Connections pill carrying the total number of connections |
| match-expanded-*.html | A card opened up: all visible photos, what they are here for, what you share (artists, a song, genres), and the "Tap to play" fallback state of the music band. "Report or block" is built as "Block <name>" until 0030 adds reports |
| match-mutual-*.html | Matched: both photos, WhatsApp and Instagram buttons, and "Keep swiping". The only moment handles appear outside Connections |
| connections-*.html | People you matched with, newest first, with a one-line shared-music summary and a button per handle they have. A row with no handle says so |
| matches-empty-*.html | The stack is finished: "You've seen everyone for now", with "Add to your taste" and "See your connections" |
| matches-no-photo-*.html | Browsing needs a photo set to Everyone: shows your photos and their visibility, and a way to the photo grid |
| profile-handles-*.html | "How matches reach you": WhatsApp number and Instagram handle, with the validation error state. Build ONLY this handles section into /profile |
| profile-*.html | Taste profile: 3 pinned songs, genres, intents, photo visibility, privacy note |
| artist-upload-*.html | Upload audio (max 10 MB), cover art, title, genre, ownership confirmation |
| report-block-*.html | Report a person: reasons (pretending to be someone else, harassment or threats, inappropriate photos, seems to be under 18, spam or a scam, something else), a 500 character box that is required for "Something else", an "Also block" checkbox and "We review every report." |
| report-track-*.html | Report a track: reasons (it isn't their music, hateful or offensive, spam, something else), an optional box that asks where the original is, and the same "Also block" checkbox |
| report-done-*.html | Report sent. Says whether the person was blocked too, and that an unblock never brings a connection back |
| connection-options-*.html | The bottom sheet from a Connections row: Report, Block, Cancel |
| block-confirm-*.html | "Block <name>?": what disappears, that a connection ends for good even after an unblock, and that they are not told |
| artist-options-*.html | The artist page's "More options" sheet: Report and Block (you unfollow), with a pointer that a track is reported from the ⋯ on that track |
| blocked-people-*.html | Settings, Blocked people: your own blocks with an initial, how long ago, and Unblock. No photos, on purpose |
| owner-takedown-*.html | What an owner sees after a takedown: the studio row "Taken down after a report", a photo slot "Removed after a report / Can't be changed", and the wording the matches no-photo screen uses when the removed photo was the only Everyone one |
| suspended-*.html | The suspended screen: the fact only, no reason, reply to the email, Sign out |
| admin-reports-*.html | /admin/reports: Open and Closed, grouped by item with a count and the reporters' words but never the reporters; Suspend, Take down and Dismiss; the "this report is about you" refusal; and an admin-only Reverse takedown |
| settings-*.html | Appearance toggle, privacy rows, terms, sign out |
| matches-rich-*.html | The richer match card, which REPLACES matches-*.html once built: a "Get OAU verified" banner above the card, the OAU verified badge beside the name, course and level, music-skill chips, intent chips, the music-only reason |
| match-expanded-rich-*.html | The richer expanded card, which REPLACES match-expanded-*.html: badge, course and level, "In music" skills, the prompt and the answer, "Here for", what you share |
| match-mutual-rich-*.html | The richer mutual screen, which REPLACES match-mutual-*.html: a suggested opener built on the device from a shared artist and the other person's skills or prompt (no AI, nothing stored), a Copy button, then WhatsApp, Instagram and "Keep swiping" |
| profile-about-*.html | "About you", all optional: course (the design says Department: the label is Course; suggestions as you type, any text accepted), level, up to four music skills, one prompt and a 120-character answer with a counter |
| verify-start-*.html | OAU verification, step 1: what it gives you and the student email box. Headline is "Verify your OAU student email" (the design's "Get OAU verified" and "Show you're really at OAU" are superseded, docs/DECISIONS.md "OAU verification") |
| verify-code-*.html | Step 2: the six-digit code, the masked address, "Check Spam or Junk", Send a new code, Use a different email |
| verify-done-*.html | Verified: the badge on the member's own card and a link to Matches |

## Behavior notes
- Matches: swipe right or tap ✓ to connect, swipe left or tap ✗ to pass. A pass is silent: nobody is told. Handles show only on a mutual hi (match-mutual) and afterwards in Connections. An ambient music band sits at the top of the screen; see docs/DECISIONS.md, Matching, for how it behaves.
- profile-handles-*.html is the one part of the profile screens that is current: its handles section is built into /profile. The rest of profile-*.html stays stale, as described below.
- The "Meet someone" intent is visible to a person only when they chose it too; "Friends", "Jam partners", "Events" and "Network" are shown freely. It carries a padlock on the chip; the others do not.
- Five intents, pick at most 4, so the chip row shows a "n of 4" count. The profile-*.html screens still draw the old "Open to something more" chip and are stale on this point (it was replaced in 0021). They are stale on photos too: they show one picture and a profile-wide "Who can see my photo" segmented control, where the app now has a six-slot grid with the control under each slot.
- Photo visibility is PER PHOTO, not per profile: six slots, each one "Everyone", "Matches only" or "Hidden", defaulting to "Everyone". The control sits inline under every slot and reads "Visible to: Everyone — change", tapping to cycle. It must never be moved into a menu: the default is open, so the setting being visible is the thing that makes the default fair. PhotoStep in onboarding carries the same control with the same default.
- Deleting a photo leaves its slot empty. Nothing shifts up, so slot 2 stays slot 2.
- Slot 1 is the primary — the nav avatar and the artist page. An artist may restrict it like any other; the artist page then shows their initial.
- Mini-player persists across Feed, Chart and Profile. On Matches it is hidden ONLY while the ambient band owns the player: if feed audio is playing when /matches opens, the mini-player stays and no band is shown.
- Audio: artists upload their own tracks, compressed for playback. No cap on how many — 0026 dropped it. 10 MB a file is the only ceiling, so the "3 of 5 tracks" badge in design/screens/artist-upload-*.html is stale and was never built.
