# Working routine with the user

## For every feature
1. Plan: list the files you will change and any questions. Wait for answers.
2. Migrations first: write supabase/migrations/NNNN_name.sql. Show it. The user sends it to an independent reviewer and returns with changes. Do not write dependent app code until it is approved (you may write independent code meanwhile).
3. The user applies it in the Supabase SQL editor; then checks grants and runs `npm run check:schema`.
4. Tests: pgTAP files in supabase/tests (same harness as 04-08). Rules: every probe catches ALL errors including assert_failure; record the caller (auth.uid()) and make each probe's caller match its comment; valid hex UUIDs; clean up only fixture ids; set up fixtures as the owner; no direct deletes from storage tables.
5. App code, then `npx tsc --noEmit`. Then the user tests in the browser.
6. The user commits (plain straight quotes) after `git status --short` shows no .env* file.

## How the user runs things (give them these exact steps)
- Apply a migration: `pbcopy < supabase/migrations/NNNN_name.sql`, open a NEW tab in the Supabase SQL editor, paste, Run. If a dialog warns about destructive operations, continue; if it warns about tables without RLS, choose "Run and enable RLS" only when the file itself enables RLS.
- Run a test: `(echo "begin;"; cat supabase/tests/NN_name.sql) | pbcopy`, new tab, paste, Run, choose "Run without RLS". Every line of the report should start with `ok`. You never type the closing `rollback;` yourself: every runnable file (01 and 03 to 17) collects its lines in a temp table and ends by raising, which aborts the transaction and prints the whole report as the text of a red error. 01 and 03 used to end with `rollback;`, and the editor then showed only "Success" and hid every result, so they were converted. 02 needs dblink and is not runnable in the editor. The leading `begin;` is required for all of them; 03 in particular uses SET LOCAL ROLE and would pass for the wrong reason without it.
- Clean-up check after a test: `select count(*) from auth.users where id::text like any (array['<fixture prefixes>']);` and `select tgname, tgenabled from pg_trigger where tgrelid='public.tracks'::regclass and not tgisinternal;` (all `O`).
- Review package for the independent reviewer: `cat <named files> > ~/Desktop/review-N.txt` (no wildcards), then `wc -c` and `grep -nE "eyJ|sb_secret|service_role_key=.+"` (must print nothing).
- Permissions check: has_column_privilege / has_function_privilege queries, expecting false for anon and for forbidden columns.

## Tone
Short, concrete, numbered. Say plainly what you did not verify. Do not claim code works without evidence.
