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
   | `supabase/migrations/0003_signup_rate_limit.sql` | `signup_attempts`, `check_rate_limit()`, cleanup |

3. Run `supabase/seed.sql` in the SQL editor. It prints five bootstrap codes,
   flagged `is_bootstrap`. They are generated in the database at run time —
   no real code is ever committed to this repository.
4. Auth → URL Configuration → add `<your-url>/auth/callback` to **Redirect
   URLs** (e.g. `http://localhost:3000/auth/callback`). Magic links will not
   come back to the app without this.
5. Copy the project URL and **anon** key into `.env.local`. Do not add a
   service_role key — see "Secrets" below.

These migrations have **not** been run against any project by the assistant.
Review them, then run them yourself.

Bootstrap codes are created unowned, because the first admin cannot exist
before the first code. Once you have an account, promote yourself and take
ownership — in the SQL editor, by hand:

```sql
update public.profiles set is_admin = true where id = auth.uid();

update public.invites
set created_by = (select id from public.profiles where is_admin limit 1)
where is_bootstrap and created_by is null;
```

Nothing in the app promotes the first user automatically, and the app cannot
create bootstrap codes at all: it has no INSERT policy on `invites`, and
`generate_invite_code()` is revoked from `anon` and `authenticated`.

## How sign-up works

1. `/signup` — the person enters an invite code and email. A server action
   rate-limits the attempt, checks the code with `invite_is_redeemable()` and
   sends a magic link. The code is **not** consumed yet; it rides along in auth
   metadata (`invite_code`).
2. The email link lands on `/auth/callback`, which exchanges the code for a
   session.
3. With a session and no profile row, the callback calls `redeem_invite()`. It
   claims the code with a single atomic statement —
   `update … set used_by = auth.uid() where code = … and used_by is null
   returning …` — then creates the profile and issues three new codes. There is
   no read-then-write window, so two simultaneous callers cannot both win.
4. If redemption fails the session is signed out and the person lands back on
   `/signup` with a message they can act on.
5. `src/middleware.ts` sends signed-out visitors to `/signup` (preserving
   `?next=`) and anyone without a profile to `/signup?error=invite_required`.

### Rate limits

| Bucket | Limit | Window |
|---|---|---|
| per IP (`x-forwarded-for`, first entry) | 10 attempts | 1 hour |
| per email | 5 attempts | 1 hour |

`check_rate_limit(bucket, key, limit, seconds)` is the single entry point. It
stores only `sha256(lower(trim(key)))` — never the IP or the email — and the
table has RLS on with no policies plus all privileges revoked from `anon` and
`authenticated`, so nothing in the browser can read or reset it. Old windows
for the calling key are pruned on each call; `cleanup_rate_limit_rows()` sweeps
the whole table and is revoked from the app (run it in the SQL editor or
schedule it with pg_cron).

Counters live in Postgres because the app runs on serverless instances, where
an in-memory map resets on deploy and is not shared between instances.

## Tests

Both files are pgTAP and live in `supabase/tests/`. The core suite is written
to be pasted into the SQL editor between `begin;` and `rollback;` — it contains
no transaction control of its own.

```sql
begin;
-- paste supabase/tests/01_redeem_invite_test.sql
rollback;
```

| File | Covers | How to run |
|---|---|---|
| `01_redeem_invite_test.sql` | valid code, issued codes are not bootstrap, no admin auto-promotion, second claim matches zero rows, idempotent retry, already-used, unknown code | SQL editor inside `begin; … rollback;` |
| `02_redeem_invite_race_test.sql` | two sessions racing one code: exactly one wins | **Not** in the SQL editor — it needs `dblink` and committed fixtures. Use `supabase test db` (Docker) or `psql`. |

**Race check by hand**, if you would rather not use dblink. Two terminals, same
instant:

```bash
psql "$DATABASE_URL" -c "select public.redeem_invite('OHUN-XXXX')" &
psql "$DATABASE_URL" -c "select public.redeem_invite('OHUN-XXXX')" &
wait
# expect one profile row and one P0003 invite_already_used
```

## Secrets

| Value | Where it lives | Who sees it |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | `.env.local`, inlined into the bundle | public |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | `.env.local`, inlined into the bundle | public — protected by RLS |
| `SUPABASE_SERVICE_ROLE_KEY` | **not used anywhere** | nobody |

There is no service_role key in this app. Everything privileged is a
`SECURITY DEFINER` function in Postgres that authenticates with `auth.uid()`:
`redeem_invite`, `invite_is_redeemable`, `check_rate_limit`,
`generate_invite_code`. The anon key can call them, but cannot read the invites
table, mint a code, or read the rate-limit counters.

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
