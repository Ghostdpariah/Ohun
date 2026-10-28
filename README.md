# Ohun — campus music and creative platform

A campus-only music and creative app for university students. Next.js App
Router, TypeScript, Tailwind CSS v4, Supabase (from M1).

Design source of truth lives in [`design/`](./design): `README.md`,
`tokens.css` and the 390 px reference screens. The HTML screens are visual
references only — every screen is rebuilt as React components against the
tokens.

## Run it

```bash
npm install
npm run dev        # http://localhost:3000
```

```bash
npm run build      # production build
npm start          # serve the build
```

No environment variables are required yet; `.env.example` arrives with
Supabase in M1.

## Status: M0

Done in this milestone:

- Design tokens wired into Tailwind v4 as a CSS theme (`@theme inline`), so
  every utility follows `[data-theme]` at runtime. No `tailwind.config.js`.
- Theme provider with Light / Dark / System, persisted in `localStorage` under
  `ohun-theme`. Light is the default; System follows `prefers-color-scheme`.
  An inline script applies the theme before first paint, so there is no flash.
- App shell: scrolling screen area, persistent mini-player slot, four-tab
  bottom nav.
- Feed and Settings rebuilt from the reference screens.

Not wired yet, by design:

| Thing | Lands in |
|---|---|
| Chart / Matches / Profile screens (placeholder routes today) | M4–M6 |
| Genre chips filter the feed (selection is visual only) | M3 |
| Audio, save, play counts, search | M3 |
| Sign out, photo visibility, blocked people | M1, M2, M5 |

## Structure

```
src/app/(shell)/          feed + placeholder tabs, inside the nav shell
src/app/settings/         Settings, outside the shell (no nav)
src/components/           theme provider/toggle, nav, mini-player, cover art
src/components/feed/      feed header, chips, new drop, track row
src/lib/theme.ts          theme types + the pre-paint script
src/lib/mock-data.ts      placeholder feed data, replaced by Supabase in M3
design/                   tokens and HTML references (not shipped)
```

## Theming rules

- Components use semantic utilities (`bg-surface-1`, `text-accent-text`), never
  raw hex values.
- `--accent-fill` (gold) is background-only in light mode and is always paired
  with `--on-accent` text. Gold as *text* is `--accent-text`, which is blue in
  light mode and gold in dark mode.
- Minimum touch target 44 px; chips 40 px; primary buttons 48–56 px.
