# Design update (replaces files in /design/screens)

Copy these four files into `Campus/design/screens/`, replacing `profile-light.html` and `profile-dark.html`:

- `artist-profile-light.html`, `artist-profile-dark.html` (NEW). Public artist page. Plain header row (back, more options), one profile picture beside the name, "Artist" tag, "N followers · M tracks", Play and Follow buttons, the artist's tracks. No banner. No public play counts.
- `profile-light.html`, `profile-dark.html` (UPDATED). The avatar is now a button ("Change photo") with a camera badge. A "Remove photo" text button sits beside "Who can see my photo".

Notes
- Follow is hidden on your own artist page.
- The "more options" control opens the report and block sheet, which is built in M5. Omit it until then.
- All names, numbers and covers are sample data.
