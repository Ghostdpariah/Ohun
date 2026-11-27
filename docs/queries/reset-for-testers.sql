-- ONE-OFF RESET, BEFORE THE FIRST REAL MEMBERS JOIN
--
-- NOT RUN ON PRODUCTION. Written 2026-11-16, updated 2026-11-27 for migrations
-- 0035 to 0038, and run on the LOCAL Supabase (Supabase CLI + Docker) against
-- fixture accounts, where it did what this header says, twice in a row, and
-- aborted with nothing changed on a wrong admin address, on more than 200
-- accounts and on an admin address whose profile is not an admin. NOT exercised
-- locally: the storage foreign-key check (the local database has no such key, so
-- Part 1 row 53 reads "none"). It is to be READ by you and then run by hand in the
-- Supabase SQL editor of the project, and not before you have reviewed it.
--
-- THE PROJECT IS PRODUCTION (decided 2026-11-27: there is one Supabase project).
-- This file deletes every account but one. It is meant for the test data that
-- accumulated while the project was called the development project, and it can
-- only ever be run BEFORE real members join. Once they have, it deletes them. The
-- guard below (more than 200 accounts) is a seatbelt against the wrong project and
-- against a very late run; it does NOT notice 50 real members. The check that
-- matters is yours: look at Part 1, and at the project name in the dashboard,
-- before you press Run on Part 2.
--
-- WHAT IT KEEPS
--   * The auth user and the profile of the admin address below, with is_admin and
--     is_manager exactly as they are (the only admin left).
--   * app_settings (the limits, the sign-ups switch, the terms version), the
--     cron job, every table, function, policy, grant and storage bucket.
--   * private.notify_key (0035): the hash of NOTIFY_RECIPIENTS_KEY. It is the
--     server's key, not a person's data, and it is never touched.
--   * Campaign referral links, and the admin's own member link. Their counts are
--     worked out from profiles.referred_by_link, so they fall to zero by
--     themselves once their joiners are gone.
--
-- WHAT IT DELETES
--   * Every other account in auth.users (your other test account included) and
--     everything that hangs off them (the cascade map is below).
--   * For the kept admin, everything a person accumulates: pinned songs, photo
--     rows, the artist row (and with it every track), saves, follows, plays, taps,
--     events, match offers and decisions, blocks, reports, takedowns and the
--     suspension history, artist applications.
--   * For the kept admin, since 0035 and 0037: their rows in notification_opt_outs
--     (their emails switch goes back to the default, ON), private.oau_pending (a
--     code that was waiting) and private.oau_verified_emails (the student email they
--     verified, which becomes free to verify again). Every other account's rows in
--     the three tables go with the cascade.
--   * Legacy invite codes, and the rate-limit rows (signup_attempts).
--   * Member and artist referral links of everybody else (an ON DELETE SET NULL
--     leaves them behind as owner-less links that would still take joins) and the
--     admin's artist link.
--
-- THE ADMIN BECOMES A FRESH TESTER
--   display_name_set = false (so the name step appears), genres and intents empty,
--   the consent columns cleared (so /accept-terms asks again), and the handles,
--   legacy photo_url, age confirmation, referred_by_link, invited_by and
--   suspended_at cleared. Since 0037 also course, level, music_skills ('{}'),
--   prompt_key, prompt_answer and oau_verified_at (so the About-you screen and the
--   verification flow start from nothing). is_admin and is_manager are left exactly
--   as they are. display_name is deliberately NOT written: the trigger
--   profiles_display_name_set_trg (0007) sets display_name_set back to true on any
--   UPDATE that names the display_name column. The old name stays in the column
--   and is never shown while the flag is false.
--
-- HOW TO RUN IT: THREE PARTS, ONE AT A TIME
--   The editor shows the result of the LAST statement only, so each part is a
--   separate run: select the part (or paste it into a new tab) and run it.
--     PART 1  read only. Counts what will go. Check the first rows: the project
--             is the one you mean to reset, and exactly one account matches the admin.
--     PART 2  the reset, in ONE transaction. It raises, and nothing changes, if
--             the admin address is not found exactly once, if that account is not
--             an admin, if there are more than 200 accounts, or if storage has
--             files that would block deleting accounts (see STORAGE). It also
--             raises before committing if the result is not exactly one account,
--             one profile and one admin with the same roles as before.
--             The editor may warn about destructive operations: that is expected.
--     PART 3  read only. Counts after the reset. Expect one account and one
--             profile.
--   Then EMPTY THE STORAGE BUCKETS (instructions at the bottom of the file).
--   Deleting is not undoable. There is no backup taken here: if there is anything
--   in the project you want, export it first.
--
-- CHANGING THE ADDRESS
--   It appears in PART 1 and PART 2 (and nowhere else). Change both together.
--
-- THE CASCADE MAP (from the migrations; every foreign key into a person)
--   auth.users
--     -> public.profiles                  ON DELETE CASCADE        (0001)
--          -> public.profiles.invited_by                SET NULL   (0001)
--          -> public.invites.created_by, used_by        SET NULL   (0001)
--          -> public.pinned_songs.user_id               CASCADE    (0006)
--          -> public.artists.id                         CASCADE    (0009)
--               -> public.tracks.artist_id              CASCADE    (0009)
--                    -> public.saved_tracks.track_id    CASCADE    (0011)
--                    -> public.track_plays.track_id     CASCADE    (0012)
--                    -> public.ambient_taps.track_id    CASCADE    (0028)
--                    -> public.reports.track_id         CASCADE    (0030)
--                    -> public.takedowns.track_id       CASCADE    (0030)
--               -> public.artist_follows.artist_id      CASCADE    (0011)
--          -> public.saved_tracks.user_id               CASCADE    (0011)
--          -> public.artist_follows.user_id             CASCADE    (0011)
--          -> public.track_plays.user_id                CASCADE    (0012)
--          -> public.profile_photos.user_id             CASCADE    (0022)
--               -> public.takedowns.photo_id            CASCADE    (0030)
--          -> public.referral_links.owner_id, updated_by SET NULL  (0016)  <- the
--               links SURVIVE their owner, so this file deletes them explicitly
--          -> public.profiles.referred_by_link (profile -> link)  SET NULL (0016)
--          -> public.artist_applications.user_id        CASCADE    (0024)
--          -> public.artist_applications.decided_by     SET NULL   (0024)
--          -> public.match_offers.viewer_id, candidate_id    CASCADE (0027)
--          -> public.match_decisions.viewer_id, candidate_id CASCADE (0027)
--          -> public.ambient_taps.user_id               CASCADE    (0028)
--          -> public.blocks.blocker_id, blocked_id      CASCADE    (0029)
--          -> public.suspensions.member_id              CASCADE    (0030)
--          -> public.suspensions.suspended_by, lifted_by     SET NULL (0030)
--          -> public.reports.subject_id                 CASCADE    (0030)
--          -> public.reports.reporter_id                SET NULL   (0036; it was CASCADE
--               in 0030. All reports are deleted explicitly below either way)
--          -> public.notification_opt_outs.user_id      CASCADE    (0035)
--          -> public.notification_opt_outs.set_by       SET NULL   (0035)
--          -> private.oau_pending.user_id               CASCADE    (0037)
--          -> private.oau_verified_emails.user_id       CASCADE    (0037)
--          -> public.reports.closed_by                  SET NULL   (0030)
--          -> public.takedowns.owner_id                 CASCADE    (0030)
--          -> public.takedowns.taken_down_by, reversed_by    SET NULL (0030)
--          -> public.app_events.user_id                 CASCADE    (0031)
--   public.app_settings and public.signup_attempts have no foreign keys: they are
--   not touched by the cascade (signup_attempts is cleared by hand, app_settings
--   is never touched). Supabase's own auth.* tables (identities, sessions, refresh
--   tokens) cascade from auth.users themselves.
--
-- TABLES TOUCHED (public, 22 of them exist; app_settings is the one left alone)
--   auth.users, profiles, invites, signup_attempts, artists, tracks, track_plays,
--   saved_tracks, artist_follows, pinned_songs, profile_photos, artist_applications,
--   ambient_taps, match_offers, match_decisions, blocks, app_events, suspensions,
--   reports, takedowns, notification_opt_outs, referral_links (member and artist rows
--   only), and in the private schema oau_pending and oau_verified_emails.
--   private.notify_key is read in Parts 1 and 3 and never written.
--
-- COLUMNS USED (and the migration that makes each)
--   auth.users: id, email.
--   profiles: id, is_admin (0001), is_manager (0016), display_name_set (0007),
--     genres, intents (0006), terms_accepted_at, terms_version, age_confirmed_at,
--     referred_by_link (0016), invited_by, photo_url (0001), whatsapp, instagram
--     (0027), suspended_at (0030), course, level, music_skills, prompt_key,
--     prompt_answer, oau_verified_at (0037).
--   referral_links: kind, owner_id (0016).
--   notification_opt_outs, private.oau_pending, private.oau_verified_emails and
--     private.notify_key are only counted or emptied, so no column of them is used.
--   Every other table is only counted and emptied, so no column of it is used.

-- ===========================================================================
-- PART 1 of 3: PREVIEW. Read only.
--
-- Check, before going on:
--   * the project name at the top of the dashboard is the one you mean to reset (this
--     is the PRODUCTION project: see the warning at the top of the file).
--   * "accounts matching the admin address" is 1, the profile exists, and it is
--     an admin.
--   * Anything under "delete" you did not expect.
--   * Under "storage": if a foreign key from storage.objects to auth.users is
--     listed with (on delete a) or (on delete r) and there are files, do the
--     STORAGE steps at the bottom BEFORE Part 2, or Part 2 will stop.
-- ===========================================================================
with keep as (
  select u.id
    from auth.users u
   where lower(u.email) = lower('akinbofawzaan@gmail.com')
)
select n, section, item, rows_now, plan
from (
  select 1 as n, 'check'::text as section, 'database'::text as item,
         current_database()::text as rows_now,
         'always "postgres": check the project NAME in the dashboard instead'::text as plan
  union all
  select 2, 'keep', 'accounts matching the admin address',
         (select count(*) from keep)::text, 'must be 1'
  union all
  select 3, 'keep', 'the admin profile exists',
         (select count(*) from public.profiles p
           where p.id in (select id from keep))::text,
         'must be 1'
  union all
  select 4, 'keep', 'the admin profile has is_admin',
         (select count(*) from public.profiles p
           where p.id in (select id from keep) and p.is_admin)::text,
         'must be 1'
  union all
  select 5, 'keep', 'the admin profile has is_manager (information only)',
         (select count(*) from public.profiles p
           where p.id in (select id from keep) and p.is_manager)::text,
         'left exactly as it is (an admin counts as a manager either way)'
  union all
  select 6, 'check', 'all accounts in auth.users',
         (select count(*) from auth.users)::text,
         'Part 2 refuses to run above 200 (looks like production)'
  union all
  select 7, 'delete', 'OTHER admins (deleted with their accounts)',
         (select count(*) from public.profiles p
           where p.is_admin and p.id not in (select id from keep))::text,
         'if this is not 0, somebody else is an admin and goes too'

  union all
  select 10, 'delete', 'auth.users: every other account',
         (select count(*) from auth.users u
           where u.id not in (select id from keep))::text,
         'deleted; everything that hangs off them goes with them'
  union all
  select 11, 'delete', 'public.profiles: every other profile',
         (select count(*) from public.profiles p
           where p.id not in (select id from keep))::text,
         'cascades from auth.users'

  union all
  select 12, 'delete', 'public.notification_opt_outs (0035)',
         (select count(*) from public.notification_opt_outs)::text,
         'all rows: the kept admin''s email switch goes back to the default, ON'
  union all
  select 13, 'delete', 'private.oau_pending (0037)',
         (select count(*) from private.oau_pending)::text,
         'all rows (pending verification codes)'
  union all
  select 14, 'delete', 'private.oau_verified_emails (0037)',
         (select count(*) from private.oau_verified_emails)::text,
         'all rows: every student email is free to verify again'
  union all
  select 15, 'delete', 'the kept admin: About-you fields and OAU verification set',
         (select count(*) from public.profiles p
           where p.id in (select id from keep)
             and (p.course is not null or p.level is not null
                  or cardinality(p.music_skills) > 0
                  or p.prompt_key is not null or p.prompt_answer is not null
                  or p.oau_verified_at is not null))::text,
         'cleared: course, level, music_skills, prompt_key, prompt_answer, oau_verified_at'

  union all select 20, 'delete', 'public.takedowns',
         (select count(*) from public.takedowns)::text, 'all rows'
  union all select 21, 'delete', 'public.reports',
         (select count(*) from public.reports)::text, 'all rows'
  union all select 22, 'delete', 'public.suspensions',
         (select count(*) from public.suspensions)::text, 'all rows (the history)'
  union all select 23, 'delete', 'public.blocks',
         (select count(*) from public.blocks)::text, 'all rows (the history)'
  union all select 24, 'delete', 'public.match_decisions',
         (select count(*) from public.match_decisions)::text, 'all rows'
  union all select 25, 'delete', 'public.match_offers',
         (select count(*) from public.match_offers)::text, 'all rows'
  union all select 26, 'delete', 'public.ambient_taps',
         (select count(*) from public.ambient_taps)::text, 'all rows'
  union all select 27, 'delete', 'public.track_plays',
         (select count(*) from public.track_plays)::text, 'all rows'
  union all select 28, 'delete', 'public.saved_tracks',
         (select count(*) from public.saved_tracks)::text, 'all rows'
  union all select 29, 'delete', 'public.artist_follows',
         (select count(*) from public.artist_follows)::text, 'all rows'
  union all select 30, 'delete', 'public.app_events',
         (select count(*) from public.app_events)::text, 'all rows'
  union all select 31, 'delete', 'public.pinned_songs',
         (select count(*) from public.pinned_songs)::text, 'all rows'
  union all select 32, 'delete', 'public.profile_photos',
         (select count(*) from public.profile_photos)::text,
         'all rows (the files are in storage: see the bottom of the file)'
  union all select 33, 'delete', 'public.tracks',
         (select count(*) from public.tracks)::text,
         'all rows (the files are in storage)'
  union all select 34, 'delete', 'public.artists',
         (select count(*) from public.artists)::text, 'all rows'
  union all select 35, 'delete', 'public.artist_applications',
         (select count(*) from public.artist_applications)::text, 'all rows'
  union all select 36, 'delete', 'public.invites',
         (select count(*) from public.invites)::text,
         'all rows (the legacy invite codes)'
  union all select 37, 'delete', 'public.signup_attempts',
         (select count(*) from public.signup_attempts)::text,
         'all rows (the rate-limit counters)'

  union all
  select 40, 'delete', 'public.referral_links: member and artist links of others, and every artist link',
         (select count(*) from public.referral_links l
           where l.kind = 'artist'
              or (l.kind = 'member'
                  and not exists (select 1 from keep k where k.id = l.owner_id)))::text,
         'deleted (the foreign key leaves them behind as owner-less links)'
  union all
  select 41, 'keep', 'public.referral_links: campaign links',
         (select count(*) from public.referral_links l
           where l.kind = 'campaign')::text,
         'kept; their counts fall to zero when the joiners are gone'
  union all
  select 42, 'keep', 'public.referral_links: the admin member link',
         (select count(*) from public.referral_links l
           where l.kind = 'member'
             and exists (select 1 from keep k where k.id = l.owner_id))::text,
         'kept'
  union all
  select 43, 'keep', 'public.app_settings',
         (select count(*) from public.app_settings)::text,
         'untouched (limits, sign-ups switch, terms version)'
  union all
  select 44, 'keep', 'cron job cleanup-rate-limit',
         (select count(*) from cron.job
           where jobname = 'cleanup-rate-limit')::text,
         'untouched. If cron.job does not exist, delete this row to run Part 1'
  union all
  select 45, 'keep', 'private.notify_key (0035)',
         (select count(*) from private.notify_key)::text,
         'untouched: the hash of NOTIFY_RECIPIENTS_KEY. 1 means the key is set'

  union all
  select 50, 'storage', 'files in the avatars bucket',
         (select count(*) from storage.objects where bucket_id = 'avatars')::text,
         'NOT deleted by this file: empty it in the dashboard'
  union all
  select 51, 'storage', 'files in the audio bucket',
         (select count(*) from storage.objects where bucket_id = 'audio')::text,
         'NOT deleted by this file: empty it in the dashboard'
  union all
  select 52, 'storage', 'files in the covers bucket',
         (select count(*) from storage.objects where bucket_id = 'covers')::text,
         'NOT deleted by this file: empty it in the dashboard'
  union all
  select 53, 'storage', 'foreign keys from storage.objects to auth.users',
         coalesce(
           (select string_agg(c.conname || ' (on delete ' || c.confdeltype::text || ')', ', ')
              from pg_constraint c
             where c.conrelid = 'storage.objects'::regclass
               and c.confrelid = 'auth.users'::regclass),
           'none'),
         'if one is listed as (on delete a) or (on delete r) and there are files, empty the buckets BEFORE Part 2'
) report
order by n;


-- ===========================================================================
-- PART 2 of 3: THE RESET. One transaction.
--
-- Select from "begin;" to "commit;" and run it as one. Any error, including every
-- deliberate raise, leaves the database exactly as it was.
-- ===========================================================================
begin;

-- Who is kept. Taken from the address, with the roles recorded as they are NOW so
-- the check at the end can prove they did not move. On commit this table goes.
create temp table _keep on commit drop as
  select u.id, p.is_admin as was_admin, p.is_manager as was_manager
    from auth.users u
    left join public.profiles p on p.id = u.id
   where lower(u.email) = lower('akinbofawzaan@gmail.com');

-- Refuse to start unless everything is as expected.
do $$
declare
  v_matches integer;
  v_admins integer;
  v_accounts integer;
begin
  select count(*) into v_matches from _keep;

  if v_matches <> 1 then
    raise exception 'RESET ABORTED: the admin address matched % accounts in auth.users (expected exactly 1). Nothing was changed.', v_matches;
  end if;

  select count(*) into v_admins
    from _keep k
    join public.profiles p on p.id = k.id
   where p.is_admin;

  if v_admins <> 1 then
    raise exception 'RESET ABORTED: that account has no profile, or its profile is not an admin. Refusing to delete everybody else. Nothing was changed.';
  end if;

  select count(*) into v_accounts from auth.users;

  if v_accounts > 200 then
    raise exception 'RESET ABORTED: % accounts in auth.users. Real members may have joined, and this script is only for BEFORE they do (or it is the wrong project). Nothing was changed.', v_accounts;
  end if;

  -- Older Supabase projects have a foreign key from storage.objects.owner to
  -- auth.users with no cascade, which makes deleting an account that owns a file
  -- fail. Newer ones do not. If it exists and there are files, the buckets have
  -- to be emptied first (the STORAGE steps), or the delete below would fail
  -- halfway through its own work.
  if exists (
       select 1
         from pg_constraint c
        where c.conrelid = 'storage.objects'::regclass
          and c.confrelid = 'auth.users'::regclass
          and c.confdeltype in ('a', 'r')
     )
     and exists (select 1 from storage.objects) then
    raise exception 'RESET ABORTED: storage still has files and a foreign key from storage.objects to auth.users would block deleting accounts. Empty the avatars, audio and covers buckets in the dashboard first (see STORAGE at the bottom of this file), then run Part 2 again. Nothing was changed.';
  end if;
end
$$;

-- 1. Every other account. The cascade (see the map at the top) removes their
--    profiles and everything that hangs off those.
delete from auth.users
 where id not in (select id from _keep);

-- 2. What is left in the user-data tables belongs to the admin, or is an orphan
--    (an invite whose owner is gone). Children before parents, so no delete waits
--    on another.
delete from public.takedowns;
delete from public.reports;
delete from public.suspensions;
delete from public.blocks;
delete from public.match_decisions;
delete from public.match_offers;
delete from public.ambient_taps;
delete from public.track_plays;
delete from public.saved_tracks;
delete from public.artist_follows;
delete from public.app_events;
delete from public.pinned_songs;
delete from public.profile_photos;
delete from public.tracks;
delete from public.artists;
delete from public.artist_applications;
delete from public.invites;
delete from public.signup_attempts;
-- 0035 and 0037. Every other account's rows went with the cascade, so what is left is
-- the kept admin's: their email switch (an opt-out row means "no emails"; no row means
-- they get them), a pending verification code, and the student email they verified.
-- private.notify_key is NOT here: it is the server's key hash and is never reset.
delete from public.notification_opt_outs;
delete from private.oau_pending;
delete from private.oau_verified_emails;

-- 3. Member and artist links. A link survives the death of its owner (ON DELETE
--    SET NULL, 0016), so the dead members' links are still here, owner-less and
--    still able to take joins. Every artist link goes (the admin's artist row is
--    gone), and every member link except the admin's own. Campaign links stay.
delete from public.referral_links l
 where l.kind = 'artist'
    or (l.kind = 'member'
        and not exists (select 1 from _keep k where k.id = l.owner_id));

-- 4. The admin, as a fresh tester. is_admin and is_manager are not mentioned, and
--    display_name is not mentioned on purpose (the 0007 trigger would flip
--    display_name_set back on). The consent columns go back to null, which is what
--    makes the terms gate ask again.
update public.profiles p
   set display_name_set  = false,
       genres            = '{}'::text[],
       intents           = '{}'::text[],
       terms_accepted_at = null,
       terms_version     = null,
       age_confirmed_at  = null,
       referred_by_link  = null,
       invited_by        = null,
       whatsapp          = null,
       instagram         = null,
       photo_url         = null,
       suspended_at      = null,
       -- 0037: the About-you fields, and the OAU verification (which only
       -- verify_oau_code() writes; the owner can clear it). The prompt pair is
       -- cleared together, as profiles_prompt_pair requires.
       course            = null,
       level             = null,
       music_skills      = '{}'::text[],
       prompt_key        = null,
       prompt_answer     = null,
       oau_verified_at   = null
 where p.id in (select id from _keep);

-- Prove the result before it is kept. Any failure here undoes everything above.
do $$
declare
  v_accounts integer;
  v_profiles integer;
  v_admins integer;
  v_fresh integer;
  v_roles integer;
  v_leftover integer;
begin
  select count(*) into v_accounts from auth.users;
  select count(*) into v_profiles from public.profiles;
  select count(*) into v_admins from public.profiles where is_admin;

  if v_accounts <> 1 or v_profiles <> 1 then
    raise exception 'RESET ABORTED: % accounts and % profiles would be left (expected 1 and 1). Nothing was changed.', v_accounts, v_profiles;
  end if;

  if v_admins <> 1 then
    raise exception 'RESET ABORTED: % admins would be left (expected exactly 1). Nothing was changed.', v_admins;
  end if;

  -- The roles are what they were before.
  select count(*) into v_roles
    from _keep k
    join public.profiles p on p.id = k.id
   where p.is_admin = k.was_admin
     and p.is_manager = k.was_manager;

  if v_roles <> 1 then
    raise exception 'RESET ABORTED: the admin roles changed. Nothing was changed.';
  end if;

  -- The admin is in the fresh-tester state.
  select count(*) into v_fresh
    from _keep k
    join public.profiles p on p.id = k.id
   where p.display_name_set = false
     and p.terms_accepted_at is null
     and p.terms_version is null
     and p.genres = '{}'::text[]
     and p.intents = '{}'::text[]
     and p.course is null
     and p.level is null
     and p.music_skills = '{}'::text[]
     and p.prompt_key is null
     and p.prompt_answer is null
     and p.oau_verified_at is null;

  if v_fresh <> 1 then
    raise exception 'RESET ABORTED: the admin profile did not end up in the fresh-tester state. Nothing was changed.';
  end if;

  -- The three 0035 and 0037 tables are empty.
  select (select count(*) from public.notification_opt_outs)
       + (select count(*) from private.oau_pending)
       + (select count(*) from private.oau_verified_emails)
    into v_leftover;

  if v_leftover <> 0 then
    raise exception 'RESET ABORTED: % rows would be left in notification_opt_outs, oau_pending and oau_verified_emails (expected 0). Nothing was changed.', v_leftover;
  end if;
end
$$;

commit;

-- Shown when the transaction above has committed.
select 'RESET COMMITTED. Now empty the three storage buckets (see STORAGE below), then run Part 3.' as next_step;


-- ===========================================================================
-- PART 3 of 3: CHECK. Read only. Run after Part 2.
--
-- Expect: one account, one profile, one admin; the admin in the fresh-tester state
-- (name not set, consent empty, no taste); every deleted table at 0; app_settings
-- 1; the cron job 1; the artist links 0; the member links 0 or 1 (the admin's own).
-- The campaign links are whatever you had. Storage shows what is still in the
-- buckets: 0 once you have emptied them.
-- ===========================================================================
select n, item, rows_now, expect
from (
  select 1 as n, 'auth.users'::text as item,
         (select count(*) from auth.users)::text as rows_now,
         '1'::text as expect
  union all select 2, 'public.profiles',
         (select count(*) from public.profiles)::text, '1'
  union all select 3, 'profiles with is_admin',
         (select count(*) from public.profiles where is_admin)::text, '1'
  union all select 4, 'profiles with is_manager (as it was before)',
         (select count(*) from public.profiles where is_manager)::text,
         'whatever it was in Part 1'
  union all select 5, 'admin: display_name_set is true',
         (select count(*) from public.profiles where display_name_set)::text, '0'
  union all select 6, 'admin: consent recorded (terms_accepted_at not null)',
         (select count(*) from public.profiles where terms_accepted_at is not null)::text, '0'
  union all select 7, 'admin: genres or intents not empty',
         (select count(*) from public.profiles
           where cardinality(genres) > 0 or cardinality(intents) > 0)::text, '0'
  union all select 8, 'admin: any About-you field set (course, level, skills, prompt)',
         (select count(*) from public.profiles
           where course is not null or level is not null
              or cardinality(music_skills) > 0
              or prompt_key is not null or prompt_answer is not null)::text, '0'
  union all select 9, 'admin: OAU verified (oau_verified_at not null)',
         (select count(*) from public.profiles where oau_verified_at is not null)::text, '0'

  union all select 10, 'public.takedowns', (select count(*) from public.takedowns)::text, '0'
  union all select 11, 'public.reports', (select count(*) from public.reports)::text, '0'
  union all select 12, 'public.suspensions', (select count(*) from public.suspensions)::text, '0'
  union all select 13, 'public.blocks', (select count(*) from public.blocks)::text, '0'
  union all select 14, 'public.match_decisions', (select count(*) from public.match_decisions)::text, '0'
  union all select 15, 'public.match_offers', (select count(*) from public.match_offers)::text, '0'
  union all select 16, 'public.ambient_taps', (select count(*) from public.ambient_taps)::text, '0'
  union all select 17, 'public.track_plays', (select count(*) from public.track_plays)::text, '0'
  union all select 18, 'public.saved_tracks', (select count(*) from public.saved_tracks)::text, '0'
  union all select 19, 'public.artist_follows', (select count(*) from public.artist_follows)::text, '0'
  union all select 20, 'public.app_events', (select count(*) from public.app_events)::text, '0'
  union all select 21, 'public.pinned_songs', (select count(*) from public.pinned_songs)::text, '0'
  union all select 22, 'public.profile_photos', (select count(*) from public.profile_photos)::text, '0'
  union all select 23, 'public.tracks', (select count(*) from public.tracks)::text, '0'
  union all select 24, 'public.artists', (select count(*) from public.artists)::text, '0'
  union all select 25, 'public.artist_applications', (select count(*) from public.artist_applications)::text, '0'
  union all select 26, 'public.invites', (select count(*) from public.invites)::text, '0'
  union all select 27, 'public.signup_attempts', (select count(*) from public.signup_attempts)::text, '0'
  union all select 28, 'public.notification_opt_outs', (select count(*) from public.notification_opt_outs)::text, '0'
  union all select 29, 'private.oau_pending', (select count(*) from private.oau_pending)::text, '0'
  union all select 35, 'private.oau_verified_emails', (select count(*) from private.oau_verified_emails)::text, '0'
  union all select 36, 'private.notify_key (untouched)', (select count(*) from private.notify_key)::text,
         'unchanged from Part 1 (1 means the key is set)'

  union all select 30, 'referral_links: artist links',
         (select count(*) from public.referral_links where kind = 'artist')::text, '0'
  union all select 31, 'referral_links: member links',
         (select count(*) from public.referral_links where kind = 'member')::text,
         '0 or 1 (the admin own link)'
  union all select 32, 'referral_links: campaign links',
         (select count(*) from public.referral_links where kind = 'campaign')::text,
         'unchanged from Part 1'
  union all select 33, 'public.app_settings', (select count(*) from public.app_settings)::text, '1'
  union all select 34, 'cron job cleanup-rate-limit',
         (select count(*) from cron.job where jobname = 'cleanup-rate-limit')::text, '1'

  union all select 40, 'storage: avatars files',
         (select count(*) from storage.objects where bucket_id = 'avatars')::text, '0 once emptied'
  union all select 41, 'storage: audio files',
         (select count(*) from storage.objects where bucket_id = 'audio')::text, '0 once emptied'
  union all select 42, 'storage: covers files',
         (select count(*) from storage.objects where bucket_id = 'covers')::text, '0 once emptied'
) report
order by n;


-- ===========================================================================
-- STORAGE: do this right after Part 2 (or BEFORE it, if Part 2 stopped on the
-- storage message). SQL cannot do it: Supabase's protect_delete trigger refuses a
-- delete from storage.objects, so the files can only be removed through the
-- Storage interface.
--
-- The three buckets are  avatars  (private, profile photos),  audio  (private,
-- tracks)  and  covers  (public, track covers). EMPTY THEM, DO NOT DELETE THEM:
-- the buckets, their limits and their policies come from migrations 0010 and
-- 0013 and the app expects them to exist.
--
--   1. Open https://supabase.com/dashboard and open the project (PRODUCTION).
--      Check the project name at the top left before touching anything.
--   2. In the left sidebar click  Storage.  The list of buckets appears.
--   3. For each of  avatars,  audio  and  covers:
--        a. Click the three dots (the "..." menu) on the bucket's row.
--        b. Click  Empty bucket,  then confirm.
--      If your dashboard has no "Empty bucket" item, do it by hand instead:
--        a. Click the bucket to open it. Its contents are folders named with long
--           ids (one per person), or files.
--        b. Tick the checkbox at the top left of the list (select all).
--        c. Click  Delete  at the top, and confirm.
--        d. Reload the page; open every folder that is left, if any, and repeat.
--   4. Open each bucket again: it must say it is empty.
--   5. In the SQL editor run Part 3 and look at the three "storage:" rows. They
--      must all read 0.
--
-- Files left behind would not break anything (nothing points at them any more),
-- they would only sit there taking space and sharing a name with nothing.
-- ===========================================================================
