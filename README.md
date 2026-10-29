# Ohun — campus music and creative platform

A campus-only music and creative app for university students. Next.js App
Router, TypeScript, Tailwind CSS v4, Supabase.

Design source of truth lives in [`design/`](./design): `README.md`,
`tokens.css` and the 390 px reference screens. The HTML screens are visual
references only — every screen is rebuilt as React components against the
tokens.

## Run it

```bash
npm install
cp .env.example .env.local   # then fill in the two Supabase values
npm run dev                  # http://localhost:3000
```

Without Supabase credentials the app still renders; the route guards and the
signup form report that sign-in is not configured instead of crashing.

## Supabase setup (required for M1)

1. Create a project at supabase.com (free tier).
2. Run the migrations in order, either with the CLI
   (`supabase db push`) or by pasting each file into the SQL editor:

   | File | What it does |
   |---|---|
   | `supabase/migrations/0001_profiles_invites.sql` | profiles, invites, code generator, RLS |
   | `supabase/migrations/0002_redeem_invite.sql` | `invite_is_redeemable()`, `redeem_invite()` |
   | `supabase/migrations/0003_signup_rate_limit.sql` | `signup_attempts`, `register_signup_attempt()` |

3. Run `supabase/seed.sql`. It prints five bootstrap invite codes. They are
   generated in the database, never hardcoded in the app.
4. Auth → URL Configuration → add `<your-url>/auth/callback` to **Redirect
   URLs** (e.g. `http://localhost:3000/auth/callback`). Magic links will not
   come back to the app without this.
5. Copy the project URL and **anon** key into `.env.local`. Do not add a
   service_role key — see "Secrets" below.

Bootstrap codes have `created_by = null`. Once an admin account exists:

```sql
update public.invites
set created_by = (select id from public.profiles where is_admin limit 1)
where created_by is null;
```

## How sign-up works

1. `/signup` — the person enters an invite code and email. A server action
   rate-limits the attempt, checks the code with `invite_is_redeemable()` and
   sends a magic link. The code is **not** consumed yet; it rides along in auth
   metadata (`invite_code`).
2. The email link lands on `/auth/callback`, which exchanges the code for a
   session.
3. With a session and no profile row, the callback calls `redeem_invite()`,
   which marks the invite used, creates the profile and issues three new codes
   in one transaction.
4. If redemption fails the session is signed out and the person lands back on
   `/signup` with a message they can act on.
5. `src/middleware.ts` sends signed-out visitors to `/signup` (preserving
   `?next=`) and anyone without a profile to `/signup?error=invite_required`.

### Rate limits

| Bucket | Limit | Window |
|---|---|---|
| per IP (`x-forwarded-for`) | 10 attempts | 1 hour |
| per email | 5 attempts | 1 hour |

Counters live in Postgres (`signup_attempts`) because the app runs on
serverless instances where an in-memory map resets on deploy and is not shared.
Only a SHA-256 hash of the IP or email is stored.

## Tests

```bash
supabase test db     # needs Docker; runs everything in supabase/tests
```

| File | Covers |
|---|---|
| `01_redeem_invite_test.sql` | valid code, already-used code, unknown code, idempotent retry by the same user |
| `02_redeem_invite_race_test.sql` | two sessions racing one code: exactly one wins, the other gets `invite_already_used` |

The race test is not wrapped in a transaction (the two connections must see
committed fixtures) and needs `dblink`.

**Race check without dblink.** With two terminals against the same database:

```bash
# both fire at the same time; expect one success, one P0003
psql "$DATABASE_URL" -c "select public.redeem_invite('OHUN-XXXX')" &
psql "$DATABASE_URL" -c "select public.redeem_invite('OHUN-XXXX')" &
wait
```

## Secrets

| Value | Where it lives | Who sees it |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | `.env.local`, inlined into the bundle | public |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | `.env.local`, inlined into the bundle | public — protected by RLS |
| `SUPABASE_SERVICE_ROLE_KEY` | **not used anywhere** | nobody |

There is no service_role key in this app. Everything privileged is a
`SECURITY DEFINER` function in Postgres that authenticates with `auth.uid()`:
`redeem_invite`, `invite_is_redeemable`, `register_signup_attempt`,
`generate_invite_code`. The anon key can call them, but cannot read the invites
table or mint a code directly.

## Status

**M0 — done.** Tokens as a Tailwind v4 theme, Light/Dark/System provider,
app shell with bottom nav and persistent mini-player, feed and settings.

**M1 — done.** Invite-code sign-up, magic-link auth, RLS, sessions, avatars.

Still stubbed, by design:

| Thing | Lands in |
|---|---|
| Chart / Matches / Profile screens (placeholder routes today) | M4–M6 |
| Genre chips filter the feed (selection is visual only) | M3 |
| Audio, save, play counts, search | M3 |
| Photo visibility, blocked people, terms screens | M2, M5 |

`middleware.ts` triggers a Next 16 deprecation warning (the convention is now
`proxy.ts`). It still runs; renaming is a mechanical follow-up.

## Structure

```
src/app/(shell)/          feed + placeholder tabs, inside the nav shell
src/app/settings/         Settings, outside the shell (no nav)
src/app/signup/           signup page and its server action
src/app/auth/callback/    magic-link exchange + invite redemption
src/components/ui/        shadcn/ui primitives mapped to our tokens
src/lib/supabase/         browser, server and middleware clients
src/lib/auth-messages.ts  shared copy for signup errors
src/middleware.ts         route guards
supabase/migrations/      schema, RLS, functions
supabase/tests/           pgTAP suites
```

## Theming rules

- Components use semantic utilities (`bg-surface-1`, `text-accent-text`), never
  raw hex values.
- `--accent-fill` (gold) is background-only in light mode and is always paired
  with `--on-accent` text. Gold as *text* is `--accent-text`.
- shadcn/ui's semantic names are mapped onto these tokens in `globals.css`.
  `--color-muted` is deliberately **not** mapped: shadcn treats `muted` as a
  surface, while `--muted` here is the muted text colour. Components that want
  a muted surface use `bg-surface-2`.
- Minimum touch target 44 px; chips 40 px; primary buttons 48–56 px.
