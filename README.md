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
   | `supabase/migrations/0004_default_privileges.sql` | strips blanket grants from future tables and sequences |
   | `supabase/migrations/0005_defer_invites_used_by_fk.sql` | defers `invites_used_by_fkey` so the claim can precede the profile |
   | `supabase/migrations/0006_profile_taste.sql` | taste columns, `pinned_songs`, RLS via `is_member()` |
   | `supabase/migrations/0007_display_name_set.sql` | `display_name_set` + trigger that flips it |
   | `supabase/migrations/0008_pinned_song_source.sql` | `source`, `source_id` on pinned songs |
   | `supabase/migrations/0009_artists_tracks.sql` | `artists`, `tracks`, `is_artist()`, `publish_track()`, `remove_my_track()` |
   | `supabase/migrations/0010_storage_buckets.sql` | `covers` and `audio` buckets and their object policies |
   | `supabase/migrations/0011_saved_tracks_follows.sql` | `saved_tracks`, `artist_follows`, 500/200 limits |
   | `supabase/migrations/0012_track_plays.sql` | `track_plays`, `record_play()`, `my_track_stats()`, `my_follower_count()` |
   | `supabase/migrations/0013_avatars.sql` | `avatars` bucket, `profiles.photo_path`, `can_view_avatar()`, `set_my_photo()`, `clear_my_photo()` |
   | `supabase/migrations/0014_artist_follower_count.sql` | `artist_follower_count()` |
   | `supabase/migrations/0015_artist_photo_path.sql` | `artist_photo_path()` — one column, so `profiles` RLS stays closed |

3. Run `supabase/seed.sql` in the SQL editor. It prints five bootstrap codes,
   flagged `is_bootstrap`. They are generated in the database at run time —
   no real code is ever committed to this repository.
4. Auth → URL Configuration → add `<your-url>/auth/confirm` to **Redirect URLs**
   (one entry per address that will request links: localhost, a preview, the
   real domain). Magic links will not come back to the app without this.
5. Auth → Email Templates → **Magic Link** and **Confirm signup**, paste the
   templates in docs/email-templates.md (they use `{{ .RedirectTo }}`). If you
   leave the stock templates, `/auth/confirm` still handles them, but only in the
   browser that asked for the link.
6. Copy the project URL and **anon** key into `.env.local`, set
   `NEXT_PUBLIC_SITE_URL` to your base URL, and generate a pepper with
   `openssl rand -hex 32`. Do not add a service_role key — see "Secrets"
   below.

These migrations have **not** been run against any project by the assistant.
Review them, then run them yourself.

Bootstrap codes are created unowned, because the first admin cannot exist
before the first code. Once you have an account, promote yourself and take
ownership — in the SQL editor, by hand:

```sql
update public.profiles
set is_admin = true
where id = (select id from auth.users where email = 'YOUR-EMAIL');

update public.invites
set created_by = (select id from public.profiles where is_admin limit 1)
where is_bootstrap and created_by is null;
```

`auth.uid()` is **null** in the SQL editor — there is no request JWT — so the
lookup has to go through `auth.users.email`. Nothing in the app promotes the
first user automatically, and `is_admin` has no column privilege for
`authenticated`, so a user cannot promote themselves either.

The app cannot create bootstrap codes at all: it has no INSERT policy on
`invites`, and `generate_invite_code()` is revoked from `anon` and
`authenticated`.

## How sign-up works

`/signup` has two modes, switched by a segmented control at the top:

| Mode | Fields | Supabase call |
|---|---|---|
| **Join with a code** | invite code + email | `signInWithOtp` with `shouldCreateUser: true` and `invite_code` in metadata |
| **Sign in** | email only | `signInWithOtp` with `shouldCreateUser: false` |

Sign-in mode never creates an account, and its response is identical whether or
not the address has one — an unknown address gets the same "check your inbox"
as a real member, so the form cannot be used to enumerate members.

Joining:

1. The server action rate-limits the attempt, checks the code with
   `invite_is_redeemable()` and sends a magic link. The code is **not**
   consumed yet; it rides along in auth metadata (`invite_code`).
2. The email link lands on a sign-in route (below), which proves the person
   owns the address.
3. With a session and no profile row, `redeem_invite()` claims the code with a
   single atomic statement —
   `update … set used_by = auth.uid() where code = … and used_at is null
   returning …` — then creates the profile and issues three new codes. There is
   no read-then-write window, so two simultaneous callers cannot both win. A
   caller who already has a profile gets `already_member` and the whole
   transaction rolls back, claim included — nothing is released by hand.
4. If redemption fails the session is signed out and the person lands back on
   `/signup` with a message they can act on.
5. `src/proxy.ts` sends signed-out visitors to `/signup` (preserving `?next=`)
   and anyone without a profile to `/signup?error=invite_required`.

> **Invite codes bypass every cap.** `redeem_invite()` (0002) predates referral
> links (0016) and never reads `app_settings`, so a code still works when the
> campus has hit `max_members`, when the day has hit `max_joins_per_day`, and
> when `signups_open` is `false`. That is deliberate — a code is how an admin
> gets somebody in when the front door is shut — but two things follow that are
> easy to be surprised by:
>
> - **Switching signups off does not stop codes.** `signups_open = false`
>   closes `/join/[slug]` only. To close the code path you have to revoke the
>   codes, and every existing member is holding three the app does not yet show
>   them, so the headcount can pass `max_members` without anyone acting.
> - **A code-joined member has no consent record.** `age_confirmed_at`,
>   `terms_accepted_at` and `terms_version` stay null, because `redeem_invite()`
>   was written before those columns existed. They meet the terms interstitial
>   on first load, exactly like a member who predates 0016.
>
> They do still get a member referral link: the 0016 trigger fires on any
> `profiles` INSERT and does not care how the row arrived.

### Sign-in routes

| Route | Flow | Used by |
|---|---|---|
| `/auth/confirm?token_hash=…&type=email` | `verifyOtp` — token hash never reaches the browser | every link the app sends, with the templates in docs/email-templates.md |
| `/auth/confirm?code=…` | `exchangeCodeForSession` — PKCE, same browser only | a project still on Supabase's stock templates |
| `/auth/callback?code=…` | `exchangeCodeForSession` — PKCE | kept only for links sent before the switch to `/auth/confirm`; can be deleted an hour after |

Both call the same `finishSignIn()` helper in `src/lib/auth/finish-sign-in.ts`,
so onboarding behaviour cannot drift between them.

Every absolute URL in the app — the magic-link redirect and every redirect out
of these two routes — is built from `NEXT_PUBLIC_SITE_URL` and nothing else.
The Origin header and the request host are never consulted: both are
client-controlled, so trusting either would turn sign-in into an open redirect
that hands the token to another domain. `verifyOtp` accepts only `email` and
`magiclink` token types; recovery, invite and email_change tokens are rejected.

Both server actions that request a link send `emailRedirectTo` as
`<NEXT_PUBLIC_SITE_URL>/auth/confirm`, and the templates build the link from it:

```
{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=email
```

That is what lets one Supabase project serve localhost, a preview and the real
domain. The full templates, and the Redirect URLs list they depend on, are in
docs/email-templates.md.

### Rate limits

| Bucket | Limit | Window |
|---|---|---|
| per IP | 10 attempts | 1 hour |
| per email | 10 attempts | 1 hour |

The client IP comes from `x-vercel-forwarded-for` first, then `x-real-ip`.
`x-forwarded-for` is deliberately **not** trusted: it is client-spoofable,
which would let an attacker reset their own bucket by rewriting a header.
Without either header (local dev) every attempt shares one `unknown` bucket
rather than skipping the limit.

The server computes `hmac_sha256(RATE_LIMIT_PEPPER, ip_or_email)` and sends
only that digest to `check_rate_limit(bucket, key_hash, limit, seconds)`. The
plain IP and email never reach the database.

This is **pseudonymisation**, not encryption. The digest is stable, so repeat
attempts still land in the same bucket, but it cannot be reversed by hashing
candidate addresses unless the attacker also has the pepper — which lives only
in the server environment. Changing `RATE_LIMIT_PEPPER` resets every counter.

The table has RLS on with no policies and all privileges revoked from `anon`
and `authenticated`, so nothing in the browser can read or reset it. Old
windows for the calling key are pruned on each call;
`cleanup_rate_limit_rows()` sweeps the whole table and is revoked from the app
(run it in the SQL editor or schedule it with pg_cron).

Counters live in Postgres because the app runs on serverless instances, where
an in-memory map resets on deploy and is not shared between instances.

## Tests

All six files are pgTAP and live in `supabase/tests/`. They contain no
transaction control of their own.

**`04`, `05` and `06` end in a `RAISE`.** Paste one after `begin;` and stop
there — there is no `rollback;` to add:

```sql
begin;
-- paste 04, 05 or 06
```

The exception aborts the transaction, so fixtures, probe table and temp table
are all discarded. **The results arrive as the text of a red error.** The
Supabase SQL Editor only shows the last statement's result, so every assertion
is collected into a temp table and the final `RAISE` prints it as one message.
Read that message line by line: any line starting **`not ok`** is a failure, and
the line after it names the case that failed. A run with no `not ok` line
passed.

**`01` and `03` still need the `rollback;`.** They do not raise, so without it
their fixtures would be committed:

```sql
begin;
-- paste 01 or 03
rollback;
```

| File | Covers | How to run |
|---|---|---|
| `01_redeem_invite_test.sql` | valid code, issued codes match the app regex, `generate_invite_code()` output matches it over 20 samples, issued codes are not bootstrap, no admin auto-promotion, second claim matches zero rows, `already_member` on retry, already-used, unknown code (15 assertions) | SQL editor, pasted between `begin;` and `rollback;` |
| `02_redeem_invite_race_test.sql` | two sessions racing one code: exactly one wins | **Not** in the SQL editor — needs `dblink` and committed fixtures. Use `supabase test db` (Docker) or `psql`. |
| `03_rls_and_grants_test.sql` | anon cannot read invites/profiles/attempts; anon and authenticated cannot call `generate_invite_code` or `cleanup_rate_limit_rows`; a user cannot set `is_admin` **or** `invited_by`; a user cannot read another user's invites; `is_member()` (14 assertions) | SQL editor, pasted between `begin;` and `rollback;` — **must** be transactional, it uses `set local role` |
| `04_publishing_test.sql` | non-artist refused, a path in another artist's folder rejected by the function **and** by the path constraint, sixth published track refused, `remove_my_track` refuses another artist's track and a nonexistent id, storage delete policy refuses a referenced file and admits an orphan, artist names unique case- and space-insensitively (12 assertions) | SQL editor, pasted after `begin;` — results in a red error |
| `05_saves_follows_test.sql` | save and unsave, a removed track cannot be saved, `user_id` is not nameable on insert, own-rows-only read and delete for both tables, self-follow refused, the 500-save and 200-follow limits (16 assertions) | SQL editor, pasted after `begin;` — results in a red error |
| `06_track_plays_test.sql` | a play is counted, a repeat inside 30 minutes is not, a play after the window is, removed track and profile-less caller refused, no client access to `track_plays`, anon refused `record_play`, `my_track_stats()` own tracks only with zeros included, `my_follower_count()` (15 assertions) | SQL editor, pasted after `begin;` — results in a red error |

`05` and `06` need the published-track limit trigger to be off while their
fixtures load — 501 tracks for one artist is how the 500-save ceiling is
reached, and it is not what those files are testing. They disable it, load, and
re-enable it before any assertion runs, all inside your transaction.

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
| `NEXT_PUBLIC_TURNSTILE_SITE_KEY` | `.env.local`, inlined into the bundle; required in production (the app fails closed without it) | public. The Turnstile SECRET is never in the app: it is in the Supabase dashboard (docs/captcha.md) |
| `RATE_LIMIT_PEPPER` | `.env.local`, server only, **min 32 chars** | server process only — never in a bundle, never in the database |
| `SUPABASE_SERVICE_ROLE_KEY` | **not used anywhere** | nobody |

There is no service_role key in this app. Everything privileged is a
`SECURITY DEFINER` function in Postgres that authenticates with `auth.uid()`:
`redeem_invite`, `invite_is_redeemable`, `check_rate_limit`,
`generate_invite_code`, `is_artist`, `publish_track`, `remove_my_track`,
`record_play`, `my_track_stats`, `my_follower_count`. The
anon key can call the ones that need it (`is_artist` is granted to anon for
storage policy evaluation), but cannot read the invites table, mint a code,
or read the rate-limit counters.

## Status

**M0 — done.** Tokens as a Tailwind v4 theme, Light/Dark/System provider,
app shell with bottom nav and persistent mini-player, feed and settings.

**M1 — done.** Invite-code sign-up, magic-link auth, RLS, sessions, avatars.

**M2 — done.** Taste profile: display name, three pinned songs, genre and
intent chips, photo-visibility setting. Every control is a form posting to a
server action; there is no optimistic UI, so the page always shows what the
database holds.

| Piece | Where |
|---|---|
| Vocabulary (genres, intents, limits) | `src/lib/profile/constants.ts` — mirrors the check constraints in 0006 |
| Server-side parsing | `src/lib/profile/validate.ts` |
| Server actions | `src/app/(shell)/profile/actions.ts` |
| Profile screen | `src/app/(shell)/profile/page.tsx` |

Photo visibility is **stored only** in M2 — nothing reads it yet. "Open to
something more" is likewise stored but not yet filtered; the both-agree rule
lands with matching in M4.

**M3a — done.** Artists, uploads, and the feed from real data. The feed now
reads published tracks from the `tracks` table (newest first) with the artist
name joined from `artists`. Playback uses signed URLs from a route handler —
`audio_path` never reaches a client component. Uploads go directly from the
browser to Supabase Storage with the artist's session.

| Piece | Where |
|---|---|
| Track vocabulary, contentType map | `src/lib/tracks/constants.ts` — mirrors the check constraints in 0009 |
| Error mapping for publish/remove | `src/lib/tracks/errors.ts` |
| Feed and upload queries | `src/lib/tracks/queries.ts` |
| Cover processing (resize, WebP) | `src/lib/tracks/cover.ts` |
| Upload orchestration | `src/lib/tracks/upload-client.ts` |
| Playback route | `src/app/api/play/[id]/route.ts` |
| Feed page | `src/app/(shell)/feed/page.tsx` |
| Upload page + actions | `src/app/(shell)/upload/` |
| Feed components | `src/components/feed/feed-hero.tsx`, `feed-track-row.tsx` |
| Upload components | `src/components/upload/upload-form.tsx`, `cover-processor`, `your-tracks`, `not-artist` |

**M3b — done** (code; migrations 0011 and 0012 are applied by you, not by the
assistant). Player, saves, follows, play counts and the genre filter.

| Piece | Where |
|---|---|
| Player provider (one `<audio>`, queue, Media Session, retry) | `src/components/player/player-provider.tsx` |
| Queue arithmetic | `src/components/player/queue.ts` |
| Mini-player, Now Playing, seek bar | `src/components/player/` |
| Now Playing route | `src/app/(shell)/now-playing/page.tsx` |
| Genre filter (links, `?genre=`) | `src/components/feed/genre-chips.tsx` |
| Saves and follows (client writes through RLS) | `src/lib/social/` |
| Play reporting | `src/lib/tracks/plays.ts` |
| Counts on the upload screen | `my_track_stats()`, `my_follower_count()` |
| Saves, follows, play log | migrations 0011, 0012 |

The `<audio>` element lives in the provider, mounted by the shell layout, so
playback survives every tab change and the Now Playing screen. Now Playing is a
route rather than an overlay, so the phone's back gesture closes it.

The genre filter is a set of links, so it lives in the URL: refresh keeps it,
the back gesture undoes it, and the queue always matches the rows on screen.
Changing it never interrupts the playing track — the provider tracks the
current track by id, not by position, so a new queue cannot re-point it.

Not yet built: the report sheet (M5), so the artist page ships without a
more-options control rather than with a dead one.

**M3c — done** (code; migrations 0013–0015 are applied by you, not by the
assistant). Profile photos and the public artist page.

| Piece | Where |
|---|---|
| Avatar bucket, `photo_path`, visibility rule | `supabase/migrations/0013_avatars.sql` |
| Follower count, artist photo reader | `0014`, `0015` |
| Signed URLs (server, viewer's session) | `src/lib/profile/photo.ts` |
| Crop / resize / WebP encode / upload (browser) | `src/lib/profile/photo-client.ts` |
| Set and clear actions, ordering of deletes | `src/app/(shell)/profile/photo-actions.ts` |
| Avatar button, remove control, artist line | `src/components/profile/identity-card.tsx` |
| Artist page | `src/app/(shell)/artists/[id]/page.tsx`, `src/lib/artists/queries.ts` |
| Play / Follow | `src/components/artist/artist-actions.tsx` |
| Queue handoff, shared by feed and artist page | `src/components/player/queue-source.tsx` |

The photo path never reaches a client component. A server component reads it,
exchanges it for a **five-minute** signed URL (300 s — track audio stays at
3600 s, because a URL there has to outlive a listening session), and passes only
the URL down. A fresh one is minted on every request.

Replacing a photo is ordered: upload, `set_my_photo`, then delete the old
object. Removing is `clear_my_photo`, then delete. Doing either delete first
would leave the profile pointing at a file that no longer exists if the database
call then failed.

### First sign-in

`redeem_invite()` fills `display_name` with a readable form of the email local
part so the column is never empty. That is scaffolding, not a chosen name, and
it is **never rendered** — not as a heading, not pre-filled in an input.

`profiles.display_name_set` records whether a name has actually been chosen.
It starts false and is flipped by a trigger when `display_name` changes; the
column is not granted to `authenticated`, so a client cannot mark the generated
name as chosen. While it is false:

- `src/proxy.ts` redirects every app route to `/profile`;
- `/profile` shows only the "What should we call you?" step.

Saving a name lifts the gate on the next request.

Still stubbed, by design:

| Thing | Lands in |
|---|---|
| Chart / Matches screens (placeholder routes today) | M4–M6 |
| A screen listing saved tracks (hearts work; nothing lists them) | not scheduled |
| Blocked people, terms screens | M5 |

## Structure

```
src/app/(shell)/          feed, upload, profile, now-playing, artists/[id], placeholder tabs
src/app/api/play/[id]/    playback route handler (signed URL redirect)
src/app/settings/         Settings, outside the shell (no nav)
src/app/signup/           signup page and its server action (join + sign in)
src/app/auth/confirm/     where every sign-in link lands (token hash, or PKCE code)
src/app/auth/callback/    PKCE sign-in, kept only for links sent before the switch
src/components/ui/        shadcn/ui primitives mapped to our tokens
src/components/profile/   identity card, pinned songs, chips, privacy note
src/components/feed/      feed hero, track rows, genre chips, queue handoff
src/components/player/    provider (the audio element), mini-player, Now Playing, seek bar
src/components/upload/    upload form, cover processing, your-tracks, not-artist
src/lib/profile/          vocabulary, validation, queries
src/lib/tracks/           track vocabulary, errors, queries, cover, upload client, plays
src/lib/artists/          artist page queries
src/lib/social/           saves and follows (client writes through RLS)
src/lib/schema-contract.ts  every table and column the app touches
src/lib/auth/             shared post-verification onboarding
scripts/check-schema.mjs  verifies the contract against the database
src/lib/supabase/         browser, server and session-refresh clients
src/lib/rate-limit.ts     HMAC pseudonymisation of IP and email
src/lib/auth-messages.ts  shared copy for signup errors
src/proxy.ts              route guards (Next 16 renamed middleware -> proxy)
supabase/migrations/      schema, RLS, functions
supabase/tests/           pgTAP suites
```

## Schema contract

`src/lib/schema-contract.ts` lists every table and column the app reads or
writes. Queries build their select list from it (`selectList("profiles")`)
rather than an inline string, so a renamed column fails in one obvious place
instead of silently returning `null`.

```bash
npm run check:schema
```

The script needs no credentials and makes no network calls. It reads the
contract and prints one SQL statement to paste into the Supabase SQL Editor:

```sql
with expected(tbl, col) as (values ('profiles', 'id'), ...)
select e.tbl, e.col
from expected e
left join information_schema.columns c
  on c.table_schema = 'public'
 and c.table_name   = e.tbl
 and c.column_name  = e.col
where c.column_name is null
order by e.tbl, e.col;
```

**No rows returned means the code and the database agree.** Any row names a
column the code expects but the database does not have. There is nothing to
parse, no exit code to interpret, and no key to grant — `service_role` is never
involved, and anon gets no extra access.

## Schema inventory

Everything the code touches, and where it is created.

### Tables

| Table | Columns | Migration |
|---|---|---|
| `profiles` | `id`, `display_name`, `photo_url`, `is_admin`, `invited_by`, `created_at` | 0001 |
| | `genres`, `intents`, `photo_visibility` | 0006 |
| | `display_name_set` | 0007 |
| | `photo_path` — legacy `photo_url` is unused and has no update grant | 0013 |
| `invites` | `id`, `code`, `created_by`, `used_by`, `used_at`, `is_bootstrap`, `created_at` | 0001 |
| `signup_attempts` | `bucket`, `key_hash`, `window_start`, `attempts` | 0003 |
| `pinned_songs` | `id`, `user_id`, `position`, `title`, `artist`, `created_at` | 0006 |
| | `source`, `source_id` | 0008 |
| `artists` | `id` (→ `profiles.id`), `artist_name`, `created_at` | 0009 |
| `tracks` | `id`, `artist_id` (→ `artists.id`), `title`, `genre`, `audio_path`, `size_bytes`, `rights_confirmed_at`, `status`, `created_at` | 0009 |
| | `cover_path`, `cover_thumb_path` | 0009 |
| `saved_tracks` | `user_id` (→ `profiles.id`, default `auth.uid()`), `track_id` (→ `tracks.id`), `created_at`, PK `(user_id, track_id)` | 0011 |
| `artist_follows` | `user_id` (→ `profiles.id`, default `auth.uid()`), `artist_id` (→ `artists.id`), `created_at`, PK `(user_id, artist_id)` | 0011 |
| `track_plays` | `id` (bigint identity), `user_id`, `track_id`, `played_at` | 0012 |

### Functions

| Function | Kind | Migration |
|---|---|---|
| `generate_invite_code()` | SECURITY DEFINER | 0001 |
| `is_member()` | SECURITY DEFINER | 0001 |
| `invite_is_redeemable(text)` | SECURITY DEFINER | 0002 |
| `redeem_invite(text)` | SECURITY DEFINER | 0002 |
| `check_rate_limit(text,text,int,int)` | SECURITY DEFINER | 0003 |
| `cleanup_rate_limit_rows(interval)` | SECURITY DEFINER | 0003 |
| `mark_display_name_set()` | SECURITY DEFINER, trigger | 0007 |
| `is_artist()` | SECURITY DEFINER | 0009 |
| `enforce_published_track_limit()` | SECURITY DEFINER, trigger | 0009 |
| `publish_track(text,text,text,text,text,boolean)` | SECURITY DEFINER | 0009 |
| `remove_my_track(uuid)` | SECURITY DEFINER | 0009 |
| `enforce_saved_track_limit()` | SECURITY DEFINER, trigger (500/member) | 0011 |
| `enforce_follow_limit()` | SECURITY DEFINER, trigger (200/member) | 0011 |
| `record_play(uuid)` | SECURITY DEFINER | 0012 |
| `my_track_stats()` | SECURITY DEFINER, returns `(track_id, plays, saves)` | 0012 |
| `my_follower_count()` | SECURITY DEFINER, returns `bigint` | 0012 |
| `can_view_avatar(uuid)` | SECURITY DEFINER, returns `boolean` | 0013 |
| `set_my_photo(text)` | SECURITY DEFINER | 0013 |
| `clear_my_photo()` | SECURITY DEFINER | 0013 |
| `artist_follower_count(uuid)` | SECURITY DEFINER, returns `integer` | 0014 |
| `artist_photo_path(uuid)` | SECURITY DEFINER, returns `text` | 0015 |

### Policies

| Table | Policy | Migration |
|---|---|---|
| `profiles` | `profiles_select_own`, `profiles_update_own` | 0001 |
| `invites` | `invites_select_own` | 0001 |
| `pinned_songs` | `pinned_songs_select_own`, `_insert_own`, `_update_own`, `_delete_own` | 0006 |
| `artists` | `artists_select_members`, `artists_update_own` | 0009 |
| `tracks` | `tracks_select_published` (own rows regardless of status), `tracks_update_own` | 0009 |
| `storage.objects` | `covers_read_members`, `covers_insert_own`, `covers_delete_own` | 0010 |
| | `audio_read_members`, `audio_insert_own`, `audio_delete_own` | 0010 |
| | `avatars_insert_own`, `avatars_delete_own`, `avatars_read_visible` (no update) | 0013 |
| `saved_tracks` | `saved_tracks_select_own`, `_insert_own`, `_delete_own` | 0011 |
| `artist_follows` | `artist_follows_select_own`, `_insert_own`, `_delete_own` | 0011 |
| `track_plays` | **none** — RLS on, no policies, no grants | 0012 |

### Play data retention — needed before launch

`track_plays` is an append-only log of **per-user listening history**: one row
per person, per track, per 30-minute window. It grows forever and nothing
prunes it.

**Before launch it needs a retention rule: delete rows older than 12 months.**
Nothing is built for this yet — deliberately, so the decision is made on
purpose rather than by a default someone forgot to review.

The shape it will take, when it is built:

```sql
delete from public.track_plays where played_at < now() - interval '12 months';
```

Run it in the SQL editor by hand, or schedule it with `pg_cron`. Two things to
decide at that point, not now: whether counts shown on the upload screen should
survive the purge (they are live aggregates, so they will drop), and whether a
year is the right window for a campus app where most listeners are on a
four-year course.

`my_track_stats()` is a live aggregate over this table, so a purge lowers the
numbers an artist sees. That is the honest behaviour — the alternative is a
denormalised counter that drifts.

### Storage rules

| Bucket | Public | Size | Types | Who writes |
|---|---|---|---|---|
| `covers` | yes | 1 MB | `image/webp` | artists, own folder, `.webp`, insert only |
| `audio` | **no** | 10 MB | `audio/mpeg`, `audio/mp4` | artists, own folder, `.mp3`/`.m4a`, insert only |
| `avatars` | **no** | 1 MB | `image/webp` | members, own folder, `.webp`, insert only |

- **No UPDATE policy on any bucket.** Nothing is overwritten, including your own
  objects; a new upload is always a new name.
- **Delete is artists-only for covers and audio, own folder only, and only for
  objects no track references.** That last clause is what makes "failed publish
  deletes its uploads" safe: cleanup can remove an orphan, never the file behind
  a row. `avatars` is the exception: members may delete anything in their own
  folder, because replacing or removing a photo is a normal thing to do.
- **Reading an avatar goes through `can_view_avatar()`**, not a plain membership
  test: members only, then the owner, then anyone for an artist. A malformed
  folder name is mapped to `null` before the uuid cast, so it reads as "no"
  rather than raising inside the policy.
  **Two future changes land in that one function and nowhere else:** M4 adds the
  matched-pair case (per `profiles.photo_visibility`), and M5 **must** make it
  return `false` for blocked pairs — checked before the matched-pair branch, so
  a block beats a match. Every reader of a photo, including the storage policy
  and `artist_photo_path()`, goes through this function, which is why it is the
  only place either rule needs to be written.
- **Folder ownership is the rule.** `(storage.foldername(name))[1]` must equal
  `auth.uid()`. `owner_id` is not used: storage leaves it null on uploads that
  carry no owner claim, so it is not a reliable ownership test.
- **Size is measured, type is declared.** The size limit and `size_bytes` are
  facts about the bytes storage received. The mime type is whatever
  `Content-Type` the client sent, so `allowed_mime_types` guards against
  accidents, not against a determined caller. The upload code therefore always
  sends an explicit `contentType` derived from the extension (`.mp3` →
  `audio/mpeg`, `.m4a` → `audio/mp4`, covers → `image/webp`) and never
  `File.type`.
- **Audio is never public.** Playback asks a route handler for a signed URL
  (3600 s) minted on the member's own session.

### What the app reads and writes

| Table | Read by the app | Written by the app |
|---|---|---|
| `profiles` | all columns in the contract (proxy, signup, profile, settings) | `display_name`, `genres`, `intents`, `photo_visibility` |
| `pinned_songs` | `id`, `user_id`, `position`, `title`, `artist`, `source`, `source_id` | `user_id`, `position`, `title`, `artist`, `source`, `source_id` |
| `artists` | `id`, `artist_name` | `artist_name` (own row only) |
| `tracks` | `id`, `artist_id`, `title`, `genre`, `cover_path`, `cover_thumb_path`, `size_bytes`, `status`, `created_at` | via `publish_track()`; `title`, `genre`, `cover_path`, `cover_thumb_path` directly |
| `saved_tracks` | `user_id`, `track_id`, `created_at` (own rows) | `track_id` (own rows; `user_id` comes from its default) |
| `artist_follows` | `user_id`, `artist_id`, `created_at` (own rows) | `artist_id` (own rows; `user_id` comes from its default) |
| `track_plays` | **nothing** — `my_track_stats()` returns counts only | **nothing** — `record_play()` only |
| `invites` | via `invite_is_redeemable()` only | via `redeem_invite()` only |
| `signup_attempts` | via `check_rate_limit()` only | via `check_rate_limit()` only |

`tracks.audio_path` is deliberately **not** in the read list: it never leaves
the server. The feed and player only ever hold a signed URL.

`track_plays` is the strictest case: no client can read it at all, and the only
two doors are `record_play()` (write, own row) and `my_track_stats()` (aggregate,
own tracks). Who listened to what is never exposed — not to other members, not
to the artist, not to the person themselves.

## Being an artist

Membership is invitation-only; being an artist is a separate, admin-granted
step. There is no client path to it — the row is inserted in the SQL Editor:

```sql
insert into public.artists (id, artist_name)
select p.id, 'Artist name here'
  from public.profiles p
 where p.id = (select id from auth.users where email = 'person@example.edu');
```

Artist names are unique, compared case- and whitespace-insensitively
(`artists_name_unique`). To rename someone, update `public.artists.artist_name`.

### Taking a track down

Takedown is a status change, not a delete: the row and the audio file both stay
so the report and block flow has something to refer to.

```sql
update public.tracks set status = 'removed' where id = '<track id>';
```

A removed track disappears from the feed immediately (the feed filters on
`status = 'published'`) but stays readable by its own artist. Artists can do
this for their own tracks in the app; this statement is for an admin acting on
someone else's track, including one that has been reported.

### Taking a profile photo down

A reported photo is cleared the same way — the pointer goes, the file stays
until you remove it:

```sql
update public.profiles set photo_path = null where id = '<profile id>';
```

**Then delete the object yourself, in the dashboard.** Storage → `avatars` →
the `<profile id>/` folder → delete the file. The SQL above only clears the
pointer; the image is still in the bucket until you do this, and anyone who
already holds a signed URL can keep loading it until that URL expires (five
minutes).

The app cannot do this for you: there is no server-side "admin deletes anyone's
photo" path, by design — the only delete policy is a member removing their own.
Deleting the object in the dashboard is the intended escape hatch.


### Song search (M2.1)

Adding or replacing a pin opens a search field that queries Apple's iTunes
Search API **directly from the browser** — Apple sends
`access-control-allow-origin: *`, and calling it client-side means each student
carries their own rate limit rather than the whole campus sharing one.

- 500 ms debounce, minimum 3 characters, in-flight requests aborted on every
  keystroke and on unmount. Identical terms are cached for the session, so a
  repeated search never hits Apple twice.
- A 403 or 429 pauses new searches for 30 seconds and says "Search is busy
  right now, type it in instead" — inside that window no request is made at
  all, rather than retrying and earning another refusal.
- Only `trackName`, `artistName` and `trackId` are read. **No artwork, no
  preview URL, no other Apple content** is displayed or stored; the cover is
  our own placeholder, keyed by slot.
- A timeout reads "Couldn't search just now. Type it in instead." — distinct
  from the busy message, because a network failure is not Apple throttling.
- Tapping a result saves with `source = 'itunes'` and `source_id = trackId`.
  The last row, "Can't find it? Type it in", opens the manual form, which
  submits `source = 'manual'` and always drops `source_id`.

## Database conventions

- **Every policy on a table other than `profiles` starts with
  `public.is_member()`.** It is `SECURITY DEFINER` precisely so it can read
  `profiles` without recursing through that table's own policy.
- Every `SECURITY DEFINER` function pins `search_path = ''`, fully qualifies
  every object it touches, and carries `revoke all … from public` plus targeted
  grants. Current set: `is_member`, `generate_invite_code`,
  `invite_is_redeemable`, `redeem_invite`, `check_rate_limit`,
  `cleanup_rate_limit_rows`, `is_artist`, `enforce_published_track_limit`,
  `publish_track`, `remove_my_track`, `enforce_saved_track_limit`,
  `enforce_follow_limit`, `record_play`, `my_track_stats`,
  `my_follower_count`.
- **Limits are enforced by triggers, not by the client.** 500 saves and 200
  follows are checked in `enforce_saved_track_limit()` and
  `enforce_follow_limit()`, each under its own transaction-scoped advisory lock
  (seeds 1 and 2, so they cannot collide with the published-track limit's
  seed 0). The client's constants only exist to say "you are at the limit"
  before a pointless round trip.
- `is_artist()` is granted to **anon as well as authenticated** on purpose.
  Storage evaluates insert policies for every role that can reach
  `storage.objects`, including anon; if anon cannot execute a function used in a
  policy, the policy raises instead of returning false and the upload fails with
  a confusing 403. It returns a boolean about the caller's own row, so nothing
  leaks.
- A failed lookup is never treated as "no row". `getProfilePageData()` and
  `getPhotoVisibility()` return `{ status: "error", table, error }` separately
  from `{ status: "no-profile" }`; pages render `<DatabaseError>` (code and
  message in development, generic in production) and the server log always
  carries the SQLSTATE. The proxy passes the request through on error rather
  than signing someone out over a schema fault.
- Row access and column access are separate layers. RLS decides *which rows*;
  column grants decide *which columns*. `authenticated` may update only
  `display_name`, `photo_url`, `genres`, `intents` and `photo_visibility` on
  their own profile, which is what makes `is_admin` and `display_name_set`
  unsettable from the client.
- `0004_default_privileges.sql` revokes the blanket `anon`/`authenticated`
  grants that Supabase applies to new objects in `public`. Tables created from
  M2 onwards start with no privileges and must be granted deliberately.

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
