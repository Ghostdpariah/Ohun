# Working routine with the user

## The rule since 2026-11-27: the Supabase project is PRODUCTION, so testing is LOCAL
There is one Supabase project and it is production. Nothing is rehearsed on it. Every migration and every pgTAP file runs on the local Supabase (Supabase CLI + Docker, on this Mac) first. The user applies a migration to production only after it has passed locally AND been reviewed.

## For every feature
1. Plan: list the files you will change and any questions. Wait for answers.
2. Migrations first: write supabase/migrations/NNNN_name.sql and its pgTAP file in supabase/tests (same harness as 04-08; the rules are under "Tests" below).
3. **Apply and test it LOCALLY:** `supabase db reset` (every migration, in order, on a clean database), then `npm run test:db` (every file, not only the new one: a migration that re-creates a shared function can break an older file). A migration that fails locally is fixed in a NEW file if the old one is already applied to production, and rewritten in place only if it has never been applied anywhere.
4. Show it. The user reviews it, and sends it to an independent reviewer, and returns with changes. Do not write dependent app code until it is approved (you may write independent code meanwhile).
5. **Only then** the user applies it to production in the Supabase SQL editor, then checks grants and runs `npm run check:schema`. `src/lib/schema-contract.ts` changes only after the user confirms it is applied.
6. App code, then `npx tsc --noEmit` and `npm run build` (which first runs `npm run check:phone`, the four things that break on an iPhone: docs/SECURITY.md lesson 12). Then the user tests in the browser. Anything that touches a photo, a file, audio, a keyboard or a gesture is tested on `npm run build` + `next start` and written in docs/STATUS.md as "NOT yet seen on an iPhone" until it has been.
7. The user commits (plain straight quotes) after `git status --short` shows no .env* file.

## Local database (Supabase CLI + Docker)
Local only, always. The CLI is used for `init`, `start`, `stop`, `status` and `db reset`. Never `supabase link`, `login`, `db push`, `db pull`, or any command with a project ref or a remote URL: `.claude/settings.json` denies them for Claude, and you should not type them either.

One-time: Docker Desktop installed. It has to be OPEN and its engine running before any of this works (the whale in the menu bar is steady). Docker's own `docker` command is not on this Mac's PATH; the scripts find it at `/Applications/Docker.app/Contents/Resources/bin/docker`.

- **Start:** `supabase start` (from the repository root). The first run downloads the images (a few GB), then applies `supabase/migrations` in order to a clean database and prints local URLs and keys. It does not run `supabase/seed.sql` (`[db.seed]` is off in `supabase/config.toml`): the tests build their own fixtures. Only auth, storage, the API and the database run locally; realtime, studio, inbucket, edge runtime and analytics are switched off in the config.
- **Status:** `supabase status`.
- **Reset:** `supabase db reset` rebuilds the local database from the migrations. Use it after adding or changing a migration, or whenever a run left something behind.
- **Run the tests:** `npm run test:db` runs every file in `supabase/tests`; `npm run test:db -- 25` runs one; `npm run test:db -- 11 20 24` runs several; add `-q` to print a transcript only for the files that fail. It does what the SQL editor did: `begin;` plus the file, through `psql` inside the local database container (there is no `psql` on the Mac itself). It prints each file's transcript and a `PASS n/n` or `FAIL` line, then a summary, and exits non-zero if any file failed. A file passes when its plan was seen, no line says `not ok`, and the count of `ok` lines equals the plan.
- **Stop:** `supabase stop` keeps the local data for next time; `supabase stop --no-backup` throws it away.
- The local keys it prints are the well-known demo keys of a local stack, not secrets, and the app is not pointed at it (`.env.local` still holds the real project's values and is never read or edited by these steps).

## Running the app against the local database (a real sign-in, a production build)
For reproducing anything that needs a signed-in member, and anything only a production build does (Link prefetch, how a Server Action response is read). It touches nothing but the local stack and reads no env file you do not name. `next dev` is NOT enough for bugs like the consent-screen one (docs/SECURITY.md lesson 10): it never prefetches.

1. `supabase start`. The local mail inbox (Mailpit) is at http://127.0.0.1:54324. The two sign-in emails are the production ones (`supabase/templates`, wired in config.toml), so the link is the token-hash link /auth/confirm expects.
2. A port other than 3000 if 3000 is taken (the examples use 3100). The address has to be in `[auth] additional_redirect_urls` in supabase/config.toml as `<address>/auth/confirm`; 3000 and 3100 are. Change the list and run `supabase stop` then `supabase start`.
3. Run the app with the local values on the command line, after a build (the `NEXT_PUBLIC_` ones are baked in at build time, so pass them to BOTH commands). `ANON_KEY` and `API_URL` come from `supabase status -o env`; they are the local stack's public demo values. Blank the two that would otherwise come from .env.local and reach the real world:
```bash
NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:54321 NEXT_PUBLIC_SUPABASE_ANON_KEY=<ANON_KEY> NEXT_PUBLIC_SITE_URL=http://localhost:3100 RATE_LIMIT_PEPPER=local-pepper-local-pepper-local-pepper NEXT_PUBLIC_SENTRY_DSN= RESEND_API_KEY= npx next build
```
   then the same variables with `npx next start -p 3100`. A cleaner way that cannot pick up .env.local at all: copy the source without `.env*` into a scratch folder (`rsync -a --exclude .next --exclude .git --exclude '.env*' --exclude /supabase --exclude /docs ./ <folder>/`, then clone node_modules into it with `cp -Rc`) and run both commands there. That is what the consent-screen reproduction did, and it also keeps this repository's `.next` (which a running `npm run start` may be serving from) untouched.
4. `node scripts/local-sign-in-link.mjs tester1@student.oauife.edu.ng http://localhost:3100` makes an invite-code member (no consent record, no display name) in the local database and prints their sign-in link. Open it in the browser. The sign-in FORM is skipped on purpose: its Turnstile check cannot pass locally.
5. If the email in Mailpit is the stock "Your Magic Link" one, Auth started before it could fetch the templates: `docker restart supabase_auth_Campus` and run the script again.
6. To start over: `supabase db reset`.

## How the user runs things (give them these exact steps)
- Apply a migration to PRODUCTION (after it has passed locally and been reviewed): `pbcopy < supabase/migrations/NNNN_name.sql`, open a NEW tab in the Supabase SQL editor, paste, Run. If a dialog warns about destructive operations, continue; if it warns about tables without RLS, choose "Run and enable RLS" only when the file itself enables RLS.
- Run a test: `npm run test:db -- NN` on the local database (above). **Never in the production SQL editor.** What the files do: every runnable file (01 and 03 to 25) collects its lines in a temp table and ends by raising, which aborts the transaction and prints the whole report as the text of an error; the runner reads that text. Every line of the report should start with `ok`. 01 and 03 used to end with `rollback;`, and the editor then showed only "Success" and hid every result, so they were converted. 02 needs dblink. The leading `begin;` is required for all of them (the runner sends it); 03 in particular uses SET LOCAL ROLE and would pass for the wrong reason without it.
- Clean-up check after a test: `select count(*) from auth.users where id::text like any (array['<fixture prefixes>']);` and `select tgname, tgenabled from pg_trigger where tgrelid='public.tracks'::regclass and not tgisinternal;` (all `O`).
- Review package for the independent reviewer: `cat <named files> > ~/Desktop/review-N.txt` (no wildcards), then `wc -c` and `grep -nE "eyJ|sb_secret|service_role_key=.+"` (must print nothing).
- Permissions check: has_column_privilege / has_function_privilege queries, expecting false for anon and for forbidden columns.

## Tests (writing a pgTAP file)
pgTAP files live in supabase/tests, numbered, with the same harness as 04-08 (the generator pattern in tests 19 and 21 to 25 copies it). Rules: every probe catches ALL errors including assert_failure; record the caller (auth.uid()) and make each probe's caller match its comment; valid hex UUIDs; clean up only fixture ids; set up fixtures as the owner; no direct deletes from storage tables; end by raising so the transaction aborts and the report is the error text (the runner and the SQL editor both read it).

## Tone
Short, concrete, numbered. Say plainly what you did not verify. Do not claim code works without evidence.
