# Status (as of 2026-11-15)

## Built and working (user-tested on localhost, unless a line says otherwise)
- M0 shell, tokens, theme toggle. M1 sign-up and sessions (invite codes, magic link, RLS, rate limits, /auth/confirm token-hash flow, proxy guards).
- M2 profile and taste (genres, intents, three pinned songs with iTunes search, display name step).
- M3a artists, direct-from-browser uploads (audio and covers), publish_track, feed from real data, signed-URL playback.
- M3b player (provider in shell, mini-player, Now Playing, seek, queue, saves, follows, play counts, genre filter, Media Session).
- M3c profile photos (private avatars bucket), public artist page, public follower count, artist_photo_path. The single-photo part of M3c is SUPERSEDED by the six-slot model below; the bucket, the browser-side crop and encode, and the direct upload are unchanged.
- Referral links, step 1 complete: /join/[slug] end to end (user-tested, consent recorded, signed-in redirect works), /invite, share controls, the studio card, /signup without a slug, /admin/links, /terms and /privacy, and the terms interstitial. The gate was verified by the user in both directions: a member with no consent record, and a version bump through /admin/links.
- Intents vocabulary and onboarding (0021): five intents, at most 4; the intents gate in src/proxy.ts; and /profile's four states, NameStep / TasteStep / PhotoStep / the profile. All user-verified in a browser: the chips, counter, padlock, the gate, and TasteStep holding its selection across a song being added.
- Email works end to end: domain ohun.ng (Whogohost registrar, Cloudflare DNS), Resend domain mail.ohun.ng verified, Supabase custom SMTP on.
- Referral step 2, committed and building clean, with NO browser test recorded: /become-artist with its four states (44d3510), /admin/artist-requests, /admin/team, the per-role settings rows and the approval and decline emails (e81af4c), and the application-arrived email to APPLICATIONS_NOTIFY_EMAIL (5b8dbf4). The SQL under them, 0024 and 0025, is applied and test 12 passes 58/58; what has not been seen is the screens and the mail actually arriving.

## Migrations
0001-0030 are ALL APPLIED to the user's development Supabase project.
0001 profiles/invites/is_member/RLS; 0002 redeem_invite; 0003 rate limit; 0004 default privileges; 0005 defer invites.used_by FK; 0006 profile taste + pinned_songs; 0007 display_name_set; 0008 pinned song source; 0009 artists/tracks/publish_track/remove_my_track; 0010 storage buckets; 0011 saved_tracks/artist_follows; 0012 track_plays/record_play/stats; 0013 avatars; 0014 artist_follower_count; 0015 artist_photo_path; 0016 referral_links, app_settings, slug helpers (slug_is_reserved, new_member_slug, new_artist_slug), triggers, backfill; 0017 lagos_day_start, referral_link_status, redeem_referral, accept_terms; 0018 counts, is_manager/is_admin, get_limits, manager functions, set_link_cap, update_limits, set_terms_version; 0019 current_terms_version; 0020 widen check_rate_limit's bucket guard AND the signup_attempts CHECK to allow join_ip, join_email, join_miss; 0021 intents vocabulary (open_to_more deleted from existing rows, then profiles_intents_known re-added as friends/jam_partners/events/network/meet_someone, with profiles_intents_max deliberately still 4); 0022 profile_photos (six slots, per-slot visibility, no client grants, can_view_photo/my_photos/set_photo_slot/clear_photo_slot/set_photo_visibility, artist_photo_path rewritten against the new table); 0023 backfill of slot 1 from profiles.photo_path carrying each row's old visibility.

0024 artist_applications + apply_to_be_artist/my_artist_application/my_roles/list_pending_applications/decide_application/set_manager/set_admin/list_managers; 0025 decide_application returns applicant_email. Both APPLIED.

0026 drop_published_track_limit, APPLIED 2026-11-13. It drops tracks_published_limit_trg and enforce_published_track_limit() from 0009, removing the per-artist cap of five published tracks entirely — the rule was on the table, not inside publish_track(), so there was no second place to check. Ran clean in the SQL editor. The catalog check — count the trigger in pg_trigger and the function in pg_proc, both of which must be 0 — was run at the same time and raised nothing, but its two counts were never pasted into the session, so what is recorded here is a clean run rather than a read of the catalog. P0005 is now unraisable and retired. An artist publishes as many tracks as they like; 10 MB a file is the only ceiling left.

0027 matching, APPLIED. Two tables: match_offers (the disposable 24-hour cache, ranks 1 to 50) and match_decisions (permanent, insert-only, with its own surrogate id so a connection outlives the offer that produced it). Both have RLS on and NO client grants. profiles gains whatsapp and instagram, both nullable and shape-checked, with `grant update (whatsapp, instagram)`. can_view_photo() is replaced to add the mutual-pair branch for photos marked 'matches', with the same signature so there is no 42P13 risk. Three functions: my_matches(), decide_match(uuid, text) and my_connections(). New codes P0046 no_photo, P0047 offer_not_found, P0048 already_decided; a decision outside pass and hi raises 22023. Verified by test 13, not by a catalog query.

0028 ambient music, APPLIED. track_plays gains `source` ('feed' or 'ambient', default 'feed') with a CHECK. record_play() keeps its signature and its 30 minute dedupe is scoped to source = 'feed'; record_ambient_play() is its ambient twin, deduping within 'ambient' only, so neither suppresses the other. my_track_stats(), my_member_link(), my_artist_link() and list_links() exclude ambient plays, so a member who merely opens /matches is not "active" and the studio play count is unchanged. ambient_taps (one per member, per track, per Lagos day; RLS on, no policies, no grants) with log_ambient_tap(); ambient_queue() (about 20 published tracks, half from taste, half random, never the viewer's own, never the same artist twice in a row when avoidable); and match_detail(p_offer_id), which returns what a card needs beyond my_matches(). One new code, P0049 ambient_track_unavailable. Verified by test 14 (48/48). docs/queries/ambient-tap-rate.sql reads the tap rate and is run by hand.

0029 blocks, APPLIED, with test 15 passing 117/117. It creates a `private` schema with four helpers, the `blocks` table (history, never deleted), block_member, unblock_member and my_blocks, replaces ten functions and four policies so that EVERY reader filters a blocked pair, and uses P0050 to P0052. See "Safety (M5)" below. Tests 03 to 08, 11, 13 and 14 exercise things it changes (the tracks, artists, saved_tracks and artist_follows policies and can_view_photo, my_matches, decide_match, my_connections, match_detail, ambient_queue, the record functions), and they were re-run after it was applied: 03, 04, 05, 06, 07, 08, 11, 13 and 14 all pass.

0030 reports, takedowns and suspension, APPLIED, with test 16 passing 155/155 and test 17 passing 109/109; tests 04 to 15 were re-run after it and pass. It took three runs to apply: the first two failed at parse time (nothing was applied) on bugs in the file's own generator, both mine, a bare apostrophe in two appended comments and a CASE inside a plpgsql IF condition (plpgsql ends an IF condition at the first THEN outside parentheses, so it is now parenthesised, with a comment saying why). Neither was SQL logic. It adds profiles.suspended_at and the tables suspensions, reports and takedowns (no client grants on any); widens tracks.status and profile_photos.visibility with 'taken_down'; redefines is_member(), is_artist(), is_manager() and is_admin() so a suspended member is none of them (is_artist() did not ask is_member() before, so a suspended artist could have kept publishing); adds suspension to private.is_hidden_from_me(); and replaces can_view_photo(), my_matches(), match_detail(), set_photo_slot(), clear_photo_slot(), set_photo_visibility(), referral_link_status(), redeem_referral() and four policies (tracks read and update, profiles_update_own, avatars_delete_own), each by additions only. New functions: file_report, admin_reports_queue, report_person_photos, take_down_track, take_down_photo, close_reports, suspend_member, lift_suspension, reverse_takedown, admin_takedowns, admin_suspended_members, and the private helpers has_open_report_on_track, photo_taken_down and write_suspension (the one writer of suspension state). Error codes P0053 to P0065; continue from P0066. App code for it (the report and takedown screens, the proxy suspended gate, the owner emails) is NOT written; src/lib/schema-contract.ts gains suspended_at together with the proxy gate that reads it. Known and accepted: a cached match card's reason can name a suspended artist for up to 24 hours; redeem_invite() and the old invite codes are not covered by the suspended-owner refusal; the last-admin refusal in suspend_member() cannot be tested with a real admin in the database (the manual run is in test 17's header).

The directory holds exactly 0001-0030.

0021, 0025, 0026 and 0027 are wrapped in an explicit `begin; ... commit;`; the rest are not. 0021's shape is drop constraint, update data, add constraint, which is precisely what leaves a table half-migrated: a failed add would have left public.profiles with no allowlist on intents at all. 0025 drops and recreates decide_application, and 0027 alters profiles, creates two tables, replaces can_view_photo() and creates three functions, so a failure part-way would leave each of those half done. 0026 is two drops, wrapped so a failed run cannot leave an orphan function behind. If any of them ever errors mid-run, `rollback;` before anything else.

### Applying 0017 or 0018 to a database that already has a draft: the 42P13 risk
Settled for development — both are applied. This section stays because it applies again, in full, the first time these files are run against the production project, and because it is the reason the production run must not be done casually.

0001-0016 are safely re-runnable (create table / index / trigger if not exists, and create or replace on functions whose signature has never moved). 0017 and 0018 are NOT, because `create or replace function` cannot change a function's RETURN type: it raises 42P13 "cannot change return type of existing function". Adding a column to a `returns table (...)` list counts as changing it.

Six functions have had more than one return type across drafts. Against the current files:
- 0017 redeem_referral(text, boolean, boolean, text): was public.profiles, now timestamptz
- 0017 accept_terms(text, boolean): was public.profiles, now timestamptz
- 0018 create_campaign_link(text, text, integer): was public.referral_links, now table (7 columns)
- 0018 set_link_active(uuid, boolean): was public.referral_links, now table (7 columns)
- 0018 set_link_cap(uuid, integer): was public.referral_links, now table (7 columns)
- 0018 list_links(text): was table (8 columns), now table (9: updated_at added)

Why this matters: the failing statement aborts the migration PART WAY THROUGH. Everything above it in the file has already applied, so the database is left half-migrated, which is the worst outcome of the three.

Run this before applying 0017 or 0018 to any database you are not certain about. It only reads the catalog:

    select p.proname,
           pg_get_function_identity_arguments(p.oid) as args,
           pg_get_function_result(p.oid) as result
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('redeem_referral', 'accept_terms', 'create_campaign_link',
                         'set_link_active', 'set_link_cap', 'list_links')
     order by p.proname;

- ZERO rows: no draft has ever been applied here. Apply both files as they are.
- Rows whose `result` already matches the list above ("timestamp with time zone", "TABLE(...)"): apply as they are; create or replace is happy when the type is unchanged.
- Any row whose `result` is `profiles`, `referral_links`, or a TABLE with the wrong columns: add the matching `drop function if exists public.<name>(<args>);` at the TOP of that file, above the first create, then apply. The file re-grants execute immediately after each create, so a drop loses nothing.

Note that `drop function` matches on the argument list, so a draft carrying DIFFERENT arguments survives the drop and `create or replace` then adds an OVERLOAD instead of replacing. If the `args` column above does not match the signature in the file, drop that row's exact signature by hand first.

0019 and 0020 carry no 42P13 risk: 0019 creates a new function, and 0020 replaces check_rate_limit with the same signature and the same return type.

## Tests (supabase/tests)
01 redeem_invite, 02 race (needs dblink, not runnable in the SQL editor), 03 RLS and grants, 04 publishing (re-run after 0026, passed), 05 saves/follows (re-run after 0026, passed), 06 plays (re-run after 0028, passed), 07 avatars, 08 artist_photo_path (re-run after its fixtures were brought up to 0022, passed), 09 referral join and caps (44 assertions), 10 referral admin and roles (50 assertions, re-run after 0028, passed), 11 profile photos and the check_rate_limit bucket guard (53 assertions, ran 1..53 all ok on 2026-11-12, and re-run after 0027, passed), 12 artist applications and the team roster (58 assertions, 58/58 after 0025), 13 matching (39 assertions, 39/39), 14 ambient music and match_detail (48 assertions, 48/48). 09 and 10 are recorded as passing in 72e4afb. The user did not paste every report for 05-08.

13 passes 39/39, and the way it counts is load-bearing. my_matches() returns every qualifying member of the whole database, and the dev database holds real profiles that share a genre with the fixture viewer, so a count over its raw output is a count of the user's real data too. Every assertion that counts rows from my_matches() therefore filters to `display_name like 'T13 %'`. The two that check the fixtures' order rank within that filtered set with row_number() instead of reading absolute rank, and the offer ids the file decides on are fetched by candidate id, never by rank — otherwise a real profile at rank 1 would be the one a hello landed on, and the test would still report plausible answers. The first run failed three count assertions on exactly this: 4 against 3, a real member with Afrobeats. Any new test that calls my_matches() inherits the rule.

13 does not cover the 24-hour expiry (one transaction, so now() never moves; the same-window half is covered by `cache_stable`), the advisory lock's serialisation (a session cannot block against itself), or the storage read policy (can_view_photo() is asserted directly, which is what the policy calls). Like 04-10 and 12 it ends by raising its own transcript, so you paste `begin;` and then the file and do not type a rollback.

Tests 16 (reports and takedowns, 0030) and 17 (suspension) pass 155/155 and 109/109. Tests 01 and 03 were rewritten after that to end like 04 to 17: they used to end with `rollback;`, so the SQL editor showed only "Success" and hid every ok / not ok line, and neither had ever given a readable result. Both now collect their lines in _tap and finish with the raising DO block, keeping every assertion (01: 15, 03: 17, plans unchanged). 01 also failed outright at its second-claim check, which wrapped an UPDATE ... RETURNING in a subquery inside is(), and Postgres requires a data-modifying WITH at the top level; it now runs as its own statement into a temp table that the assertion reads. Neither file has been re-run since the rewrite.

Test 15 (blocks, 0029) passes 117/117. Its first run had two failures, both stale assertions in the test and not faults in 0029: one still expected a cached offer to reappear after an unblock, which the ever-blocked rule forbids (inverted to expect 0), and one counted A to B block rows at the end of the file, after the test's own deliberate re-block had added a second (the count is now captured into _fixture right after the repeated block_member call). Tests 03 to 08, 11, 13 and 14 were re-run after 0029 and all pass.

Tests 04, 05, 06, 08, 10 and 11 were re-run against the database at 0001-0028 and all passed. They were the ones whose subject had changed under them: 04 and 05 for 0026 (04 inverts its sixth-track case and the two counts after it from 5 to 6, plan(12) unchanged; 05 lost its disable and enable of the dropped trigger), 06 and 10 for 0028 (record_play, my_track_stats, my_member_link, my_artist_link and list_links were replaced), and 08 and 11 for 0027 (can_view_photo was replaced).

08 needed repair before it could pass, and it is worth knowing why. It was a 0015-era file: its fixtures put a photo path on the legacy profiles.photo_path column, which artist_photo_path() has not read since 0022, and its last probe left the session as anon so the assertions died with 42501 writing the _tap temp table. Both are fixed, the five assertions are unchanged, and M's photo is now Hidden because "a photo nobody else may read" used to be the default for a non-artist and the default is Everyone now.

11 NEVER DELETES FROM storage.objects. Supabase's protect_delete trigger refuses a direct DELETE from any client ("Use the Storage API instead", 42501), which is why the fixture insert ends `on conflict do nothing` and the transaction is the only cleanup. The first run of 11 failed on exactly that, in a cleanup delete copied out of habit from the auth.users pattern in 04-10. Any new test that touches storage inherits this rule.

01 and 03 DO have the P0004 harness fix: both define a helper with `when assert_failure then` alongside `when others then`, and 01 carries the comment explaining why.

01 and 03 END WITH `rollback;`, so you paste `begin;` and then the file, and do not type the rollback yourself. Their header comments match. 04-10 are unchanged -- they self-close by raising, which aborts the transaction. Neither 01 nor 03 has been re-run since that change.

09 and 10 read app_settings and referral_links through a `public._fixture` table populated as the OWNER, because a probe running as a client role cannot read either table. The first run of 09 failed 22 of 44 assertions with 42501 for exactly that reason; the schema was correct and the test was not. See SECURITY.md lesson 3.

## Referral links: step 1 of 2 is DONE
SQL (0016-0020) and tests 09/10 are applied. The app landed in six parts, all committed:

1. d163c49 schema contract, shared constants, server queries
2. 81f11d8 /join/[slug] and the referral sign-in branch
3. 0e32550 invite screen, share controls, studio card, signup
4. 3bc6398 /admin/links, manager and admin surfaces
5. 7fe7c2f content pages, markdown renderer, MemberBadge
6. 4b339fa terms gate in proxy.ts, /accept-terms, /unavailable

Step 2 (artist applications, the manager queue and the team roster) has landed since; it is listed under Built and working. Next is the M4 app layer, starting with migration 0028; the matches design screens exist (design/screens, committed).

## Onboarding: the four /profile states
/profile renders exactly one of four things, decided in its own page component. The first three replace the page rather than sitting on it, because the gates in src/proxy.ts send people here to do one thing and a full profile screen does not say what that thing is.

1. NameStep — display_name_set is false. The only thing reachable: the name generated at sign-up is derived from the email address and must never be shown.
2. TasteStep — a name, but intents is empty. Three sections, one required: intents (1 to 4, what the gate reads), genres (optional, no cap beyond the schema's 7) and the three pinned songs (optional). Replaced IntentStep, which only asked for intents.
3. PhotoStep — ?step=photo is on the URL and the first two are done. One optional photo, written to SLOT 1 through set_photo_slot() like any other, with the same inline visibility control the grid uses. Continue (needs a photo) and Skip (does not), both landing on /feed.
4. The profile itself.

What TasteStep holds locally and what writes as you go is not uniform, and the reason is specific. Intents HAVE to be local: they are what the gate reads, so a per-tap write would make the array non-empty on the first tap, the page would re-render into state 4, and the screen would vanish mid-choice. Genres ride along because they sit on the same row, so one UPDATE covers both. Pinned songs do NOT — they are rows in another table with their own tested path, and nothing about them touches the gate, so PinnedSongs is reused as-is and writes per song.

State 3 is selected by a URL parameter rather than by anything stored, because skipping a photo is a legitimate end state and no column distinguishes "skipped" from "not asked yet". Nothing links to ?step=photo except the redirect at the end of TasteStep, so once somebody reaches /feed the parameter is gone and nothing puts it back; typing it by hand reopens an uploader that has a Skip button.

Verified in a browser. The one that was in doubt: TasteStep keeps its intent and genre selection when a song is added, even though addPinnedSong calls revalidatePath("/profile") while that selection is in component state. React reconciles the new tree with TasteStep still mounted in the same position, so the state survives — which is what makes it safe to reuse PinnedSongs here rather than deferring its writes. Anything that moves TasteStep to a different branch of the conditional, or gives it a key, would break that and should be tested the same way.

All six review revisions are now in. Revision 5 (cache referral_link_status 30 s per slug, rate-limit repeated misses per IP) landed in d163c49 and 81f11d8; the miss bucket needed 0020 before it worked at all.

Accepted in the 2026-11-11 pass, all in the SQL: A get_limits() manager-readable; B create_campaign_link() falls back to campaign_default_max_joins; C the daily cap counts a half-open range via lagos_day_start() so profiles_created_at_idx stays usable; D redeem_referral() and accept_terms() REJECT a terms version that is not app_settings.terms_version (P0030), because the slug and consent flags travel through auth user_metadata that anyone with the public anon key can write; E referral_links.updated_by and .updated_at as the accountability record, with the three write functions returning a narrowed seven-column row and list_links returning updated_at but never updated_by.

Error codes added by this work: P0030 terms_version_mismatch, P0031 not_a_member, P0032 invalid_terms_version, P0033 slug_reserved, P0034 settings_missing.

## Profile photos: six slots (0022, 0023)
A photo is a row in profile_photos, not a column on profiles. Six slots, `position` 1 to 6, each with its own visibility: everyone, matches or hidden, defaulting to EVERYONE.

- The table has NO client grants at all. Four SECURITY DEFINER functions are the only doors: my_photos(), set_photo_slot(position, photo_id), clear_photo_slot(position), set_photo_visibility(position, visibility).
- The storage key is a GENERATED column, `<user_id>/<photo_id>.webp`. A client sends the photo's uuid and never a path, so an object belonging to somebody else cannot be recorded even deliberately.
- Deleting leaves a hole. Nothing shifts up: slot 2 stays slot 2.
- Slot 1 is the main photo — the one the artist page reads. Nothing in the database enforces that; it is just the first one. An artist may set it to anything, and artist_photo_path() then returns null and the page shows their initial.
- The visibility control is INLINE under every slot, reading "Visible to: Everyone — change" and tapping to cycle. It must never move into a menu: the default is permissive, and the setting being visible at the moment the photo is added is what makes that default fair.
- A replacement does not inherit the old setting — it is a new row, so it starts at the default. Test 11 asserts this.

App surfaces: PhotoGrid (a server component, and the single place the storage path is dropped), PhotoSlotCard, VisibilityControl, and PhotoStep for slot 1 during onboarding. IdentityCard shows slot 1 and no longer edits it: one screen, one uploader.

Still on the old model and deliberately untouched: profiles.photo_path and profiles.photo_visibility (still selected, still in the schema contract, read by nothing) and 0013's set_my_photo/clear_my_photo (still exported as the setMyPhoto and clearMyPhoto server actions in photo-actions.ts, which no screen imports, and still granted to clients as RPCs: a dead write path for the cleanup landing). A later drop migration removes the columns, those two functions, the `PhotoVisibility` type and the contract entries together, as one coherent change.

## Matching (M4): built, committed, and NOT yet seen in a browser
The frozen spec is in docs/DECISIONS.md under Matching. The database half is 0027 and 0028, covered by tests 13 (39/39) and 14 (48/48). The app half is committed, `npx tsc --noEmit` and `npm run build` are clean, and NO browser test is recorded: nothing below has been run against a real session, because the app cannot be driven here without connecting to the Supabase project.

What the app is:
- /matches: the stack (swipe right to say hi, left to pass, with ✓ and ✗ as equal alternatives), the card with its photo carousel and music-only reason, the expanded card, the mutual screen, the empty state, the no-photo state (P0046) and the Connections pill with the total count. A pass and a say-hi call decide_match() straight from the browser. P0047 and P0048 move quietly to the next card.
- /matches/connections: my_connections() as a list, newest first, with "Connected X ago" and a button per handle. A row with no handle says so.
- /profile/handles, linked from a row on /profile that shows which handles are set. The same normalising runs in the form and in the server action (src/lib/matches/handles.ts), and the 0027 patterns are the third check. When the viewer has no handle, /matches shows a one-line banner above the band. The banner and the mutual screen's "Add yours" line link to /profile/handles?from=matches; the /profile row carries nothing. A successful save redirects to /matches for from=matches and to /profile otherwise, with a brief "Handles saved" on the page it lands on, and /matches is revalidated so the banner goes. A refusal stays on the form under the field.
- The music band, built into the player rather than beside it (src/components/player/player-provider.tsx). It reuses the single <audio> element, because that is the only element iOS may already have unlocked. Ambient takes over ONLY when nothing is playing; if feed audio is playing when /matches opens there is no band and the mini-player stays. play() is tried once on mount, a refusal shows "Tap to play", and a ✓ or ✗ tap resumes playback only while it is in that blocked state. When the queue runs out the next shuffle starts at once (prefetched while the last two tracks play), reordered so it is never the same order again; three tracks failing in a row stop the band and it says so. Leaving /matches pauses it and puts the feed queue back PAUSED, never resuming.
- Ambient plays are reported on the same 30 second rule as feed plays, as source = 'ambient'.
- Following the artist name in the band does NOT stop the music. Before the navigation the player leaves ambient mode with the track playing where it is, the mini-player comes back, and from that moment it is a feed play: the queue becomes just that track (the feed queue saved on entry is discarded, not restored), the 30 second counter starts over so ambient seconds never count toward record_play(), and the track reaching its end counts only if it had played 30 seconds as a feed play. A band that was paused or blocked stays paused: a navigation is not a request to start sound. ONE tap is logged with a plain browser request, not a server action, so neither it nor the handoff can delay the navigation.
- A stack that is empty when the page LOADS starts no band, no music and no queue fetch. One that empties during the session keeps its band.
- A hi that fails to send puts its card back on top with "That didn't go through. Try again." by the buttons. A failed pass stays silent and the card returns on reload.
- When a new queue arrives and its first track is by the artist who just played, the first two tracks swap. It is a repair at the seam only: it does not re-check the rest, and cannot help when the second track is by the same artist too.

Decisions made while building, each one a departure from a literal reading:
- The mutual screen shows whenever decide_match() says the pair is mutual, including when the other person has no handle yet, in which case it says so and points at Connections. Showing it only when handles come back would have made a mutual hello look like nothing happened.
- A card's later photos, and the expanded card's artist avatars, are signed on demand by server actions that call match_detail() again rather than remembering paths. The paths must not exist on the client and the server keeps no state between calls.
- The band stays on screen in the empty state, which the design leaves out, because the mini-player is hidden while ambient owns the player and the band would otherwise be the only place to pause.
- The expanded card's thumbnails include photo 1 as well as the rest, so there is a way back to it.
- Music stops when the member leaves /matches, including for Connections, with ONE exception: the artist link in the band hands the track over to the feed player still playing.

Not seen, and worth a pass before trusting any of it: the swipe on a phone; the band on an iPhone, since the iOS autoplay rule in DECISIONS is a design constraint and not a tested fact; the handles form with a local number; Connections with a row that has no handle; the mutual screen from both sides; the no-photo state; and a database with fewer than 20 published tracks, where the queue should equal the published tracks the viewer does not own and reshuffle when it runs out.

Still deliberate, recorded elsewhere: a card's signed photo URL carries the candidate's profile uuid (docs/SECURITY.md, with the /api/match-photo proxy in docs/POST_BETA.md); and M5 adds the blocked-pair test at the TOP of can_view_photo() and into my_matches()'s candidate filter, before any match branch.

## Safety (M5): landings 1, 2 and the SQL of 3 done; the report and admin screens next
The rulings are in docs/DECISIONS.md under Safety (M5), and the scope and four landings are in docs/ROADMAP.md. State: landing 1 (0029 and test 15) is applied and passing. Landing 2, the block screens, is built: `npm run build` and `npx tsc --noEmit` are clean, and NO browser test of the real flows is recorded, because every screen is behind a magic-link session and the app cannot be driven here without connecting to the Supabase project. The shared sheet, the confirm copy and the blocked-people rows were looked at on mock data at 390px in light and dark.

What landing 2 is, and where it lives: src/lib/blocks (types, names, client.ts which calls block_member and unblock_member from the browser like decide_match, queries.ts which reads my_blocks on the server) and src/components/safety (BottomSheet, OptionsSheet, BlockConfirmSheet, OptionsButton, BlockedList). Four entry points, all ending in BlockConfirmSheet, the only place block_member is called from the UI: the expanded match card (a "Block <name>" text button that opens the confirmation directly, source offer), a Connections row (the ⋯, options sheet, then confirm, source connection), the artist page (the ⋯ in the header, hidden on your own page, options sheet, confirm, then back to the feed, source artist) and Settings > Blocked people at /settings/blocked (my_blocks, Unblock, initials only). P0050 and P0052 are treated as "already done" and quietly refresh; P0031 is a full navigation to the same page so the proxy decides; anything else shows one line in the sheet. The player gained forgetArtist(): after an artist block it drops the follow, removes their tracks from the queue and stops one of theirs that is playing.

Deliberate differences from the screens: there is NO Report row anywhere until 0030, so the options sheets hold Block and Cancel only and the match card says "Block" where the design says "Report or block". The blocked-people intro says unblocking brings back their "music and page, but never a connection or a match", not "lets you see each other again", because since the ever-blocked rule an unblocked pair never returns to Matches. The artist and offer variants of the confirmation are new copy in the connection screen's three-line shape. /settings/blocked has no bottom nav, like Settings itself.

Not covered: blocking a member from a match card does not stop the ambient band's CURRENT queue on /matches, which can hold a track by that person until it reshuffles (the client never holds their id, so it cannot prune by it); the database refuses to log it and the next ambient_queue() excludes them. Blocking an artist by id (the artist page) is covered: forgetArtist() cleans the band's queue, its prefetched shuffle and the saved feed queue, and skips a playing track of theirs, though the band is never active on that page today, so that branch is unreachable from the current screens.

What 0029 does that is worth knowing before applying it:
- Every filter goes through ONE helper, private.is_hidden_from_me(). Suspension (0030) will hide a member from everyone by redefining that one function, with no call site changed.
- The helpers live in a `private` schema, not public, so a signed-in member cannot ask "has this person blocked me?". That is only true if `private` is not in the project's Exposed schemas setting (the default). The apply steps carry a query to check it.
- The rule that a pair which has EVER had a block never reconnects is applied in FOUR places: my_connections(), decide_match()'s mutual check, can_view_photo()'s matches-only branch and my_matches() (at build and on read). The ruling named the first; the next two read the same two rows and would otherwise hand back a handle or a photo, and the fourth was added on review, because an unblocked pair that never decided would reappear in each other's stack with no way to match.
- Block filters on cached match_offers are applied on READ, not by deleting rows, so a block made after a stack was cached takes effect at once.
- Policies cover everything read as the caller (feed, artist page, playback, saves). Everything that reads as the OWNER, which is every SECURITY DEFINER function, needed its own explicit call.

Not covered, by design: a cover URL or signed audio link already issued survives until it expires (docs/SECURITY.md).

## Build and deploy notes
- `npm run build` passes (2026-11-11, Next 16.4.3 with Turbopack). It had never been run before that day.
- /terms and /privacy prerender as STATIC, so content/terms.md and content/privacy.md are read once at build and the parsed text is baked into the HTML. Changing the legal text needs a rebuild, which is correct for text that consent is recorded against. The catch in src/lib/content/pages.ts means a missing file does NOT fail the build: it bakes the "not available" state into the static page, and the logServerError line in the build output is the only signal.
- `outputFileTracingIncludes` in next.config.ts is kept deliberately as insurance, not because it is load-bearing today. Static pages never need the markdown at runtime; the entry matters the moment either page stops being static, which is one `cookies()` call away, and that failure would appear in production only.
- `.claude/launch.json` is committed deliberately. It serves the production build on port 3100 (`next start -p 3100`) so a browser check can be run without touching the dev server on 3000. It needs a prior `npm run build`.

## Known issues and gaps
- Upload abuse controls are now thin, deliberately. With the per-artist count cap gone (0026), the ONLY limits on the upload path are the 10 MB per-file ceiling — enforced in three places: the tracks_size_bytes check in 0009, the audio bucket's own limit in 0010, and publish_track()'s metadata read — and the closed beta's member cap. There is NO per-artist rate limit: one artist can publish as many tracks as they like, as fast as they like, and nothing throttles it. check_rate_limit (0003, widened in 0020) covers signup and join attempts only; the upload path has never been a bucket. docs/POST_BETA.md carries the replacement as a must-have by scale.
- P0005 (track_limit_reached) is RETIRED, not free. 0026 made it unraisable; it must never be reused, for the same reason P0010 and P0037 stay free — an old client's error map would collide with the new meaning.
- redeem_invite still raises already_member with SQLSTATE P0004; any test must catch assert_failure explicitly.
- No test covers check_rate_limit's bucket guard. Nothing proves an INVALID bucket is still rejected after 0020, which is the property that stops a careless caller fragmenting counts and quietly defeating a limit. One probe closes it: `select public.check_rate_limit('made_up', repeat('a', 64), 5, 3600);` should raise 22023. Fold it into test 11 when there is one.
- The top panel of design/screens/invite-links-*.html is NOT built and cannot be. It shows "Joins today 42 of 150" and "Members 318 of 600" as progress bars; get_limits() returns the ceilings only, profiles is own-row-only under profiles_select_own, and redeem_referral() counts both numbers inline and keeps them. Drawing those bars needs a new manager-readable SECURITY DEFINER function (campus_counts, two integers). /admin/links shows the ceilings as figures instead.
- content/terms.md and content/privacy.md are PLACEHOLDERS under a Draft banner. The final text comes from the user after a Nigerian lawyer reads it.
- MemberBadge has not been seen in a browser: /profile needs a session. The copy is confirmed present in both the SSR and client bundles, and "OAU verified" survives only inside an explanatory comment in a source map.
- Each existing member still has three old invite codes the app does not show. /invite shows the referral link instead, which is the path that replaced them.
- OPEN DECISION, raised 2026-11-11 and not ruled on: the terms gate covers /api/play/[id] like every other non-public route, so bumping the terms version stops playback mid-track until the listener consents. Arguably correct — consent lapsed means stop serving — but it is a visible consequence rather than an oversight, and exempting the route is a one-line change if it is not wanted.

## Open items before the beta
- **iPhone not yet tested on a real build.** Check it on the first Vercel preview: until then nothing has run on a real phone. (1) The ambient band on /matches either plays or shows "Tap to play"; the iOS autoplay rule in docs/DECISIONS.md is a design constraint, not a tested fact. (2) Tapping the photo halves changes the photo on a touch screen. Mouse testing passed; touch is unverified.
  - Possible touch bug: the swipe handler may treat a tap as a drag start. Where to look: src/components/matches/match-card.tsx takes pointer capture once the pointer has moved more than DRAG_START (6 px), and then ignores the click that follows (ignoreAfterDrag). A fingertip can move more than 6 px during an ordinary tap, which would mark it as a drag and swallow the photo tap. [Likely cause, not confirmed.] If that is it, raise DRAG_START, or decide tap versus drag on pointerup instead of on pointermove.
