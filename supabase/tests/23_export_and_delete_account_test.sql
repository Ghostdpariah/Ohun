-- pgTAP: 0036, "Download my data" and "Delete my account".
--
-- Run it AFTER 0036 is applied, as `begin;` plus this file, in the SQL editor
-- with "Run without RLS". It ends by raising on purpose, which prints the report
-- and rolls everything back (docs/WORKFLOW.md). It deletes real rows in the
-- transaction (it makes itself the only admin to test the last-admin rule), and
-- the rollback restores every one of them.
--
-- What it proves
--   EXPORT
--   * the file has exactly the sections the header of 0036 promises, and one
--     person's export holds that person's own rows: profile with their own email
--     and handles, taste, pinned songs, photo slots, plays, saves, follows,
--     ambient taps, app events, decisions, connections, blocks, reports.
--   * OTHER PEOPLE'S PRIVATE DATA IS NOT IN IT: no user id anywhere, no email, no
--     handle, no report details, no name of somebody they only passed on. The
--     person they are connected with appears as a display name and a date, the
--     blocked person as a display name ('A member' if they never chose one), and
--     the keys of those entries are exactly those.
--   * the same holds from the other side: the connected person's export does not
--     contain the subject's handles or email.
--   * an artist's export holds the artist page and tracks without the audio path;
--     a non-artist's has a null artist.
--   * a suspended member, a signed-in visitor with no profile and a signed-out
--     caller get nothing.
--   DELETE
--   * a reporter who deletes their account leaves their report in the queue, still
--     open, with no reporter; two such reports on one item do not collide; the
--     manager queue still lists the item; the column is nullable and its one foreign
--     key is ON DELETE SET NULL.
--   * an OPEN report about the person, about one of their tracks, a takedown of a
--     track or of a photo still in force: each blocks BOTH steps (account_under_review,
--     P0072) and prepare deletes nothing before refusing; once the report is
--     dismissed or the takedown reversed, the same member can delete.
--   * both steps refuse without the exact word DELETE (wrong case, blank, null);
--     a suspended member, no profile and a signed-out caller are refused.
--   * the only admin cannot delete themselves in either step; once there is a
--     second admin they can; and then the second one is the last and cannot.
--   * an artist's prepare step deletes their tracks and keeps the artist row (so
--     is_artist() stays true while their files are removed), and is safe twice;
--     the delete removes the artist, and other people's plays, saves, follows and
--     taps of those tracks go with it, while those people stay.
--   * deleting an ordinary member removes the auth user, the profile and every
--     row of theirs except the reports they filed, BOTH directions of decisions,
--     their member link, and their
--     unused invite codes; leaves a used invite code with no owner; leaves the
--     person who joined through their link as a member with no attribution;
--     leaves a campaign link a manager touched, with the manager blanked; leaves
--     everybody else's data alone; takes the connection out of the other
--     person's list.
--   * a second call after deletion is refused (not_a_member).
--
-- Not covered
--   * The storage files. A test inside one transaction cannot call the Storage
--     API, and a delete from storage.objects is refused by Supabase's own trigger.
--     That is the app side, tested by hand against a real artist account.
--   * That storage.objects.owner has no foreign key to auth.users that blocks the
--     delete: run the query in the header of 0036 once.
--   * The 5000-row cap on plays, taps and events: it would need 5001 fixture rows.
--   * The deletion of a suspended member's record: refused, by design (see 0036).
--
-- Plan: 99.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(99);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   X    the subject: an ordinary member with data of every kind
--   Y    X's mutual connection (and X's report target)
--   Z    somebody X passed on
--   B    somebody X blocked, with a chosen name
--   U    somebody X blocked, who never chose a name
--   AR   an artist (two tracks) whom X plays, saves, follows and taps
--   ADM  an admin, made the ONLY admin below
--   ADM2 a second admin, promoted later
--   S    a suspended member
--   N    signed in with no profile
--   W    a member who joined through X's invite link
-- ---------------------------------------------------------------------------
delete from public.invites where code like 'OHUN-T23%';
delete from public.referral_links where slug = 't23-campaign';
delete from auth.users where id in ('23a00001-0000-0000-0000-000000000001', '23a00002-0000-0000-0000-000000000002', '23a00003-0000-0000-0000-000000000003', '23a00004-0000-0000-0000-000000000004', '23a00005-0000-0000-0000-000000000005', '23a00006-0000-0000-0000-000000000006', '23a00007-0000-0000-0000-000000000007', '23a00008-0000-0000-0000-000000000008', '23a00009-0000-0000-0000-000000000009', '23a0000a-0000-0000-0000-00000000000a', '23a0000b-0000-0000-0000-00000000000b', '23a0000c-0000-0000-0000-00000000000c', '23a0000d-0000-0000-0000-00000000000d', '23a0000e-0000-0000-0000-00000000000e', '23a0000f-0000-0000-0000-00000000000f');

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '23a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't23.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't23.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't23.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't23.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't23.5@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a00006-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 't23.6@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a00007-0000-0000-0000-000000000007', 'authenticated', 'authenticated', 't23.7@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a00008-0000-0000-0000-000000000008', 'authenticated', 'authenticated', 't23.8@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a00009-0000-0000-0000-000000000009', 'authenticated', 'authenticated', 't23.9@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a0000a-0000-0000-0000-00000000000a', 'authenticated', 'authenticated', 't23.10@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a0000b-0000-0000-0000-00000000000b', 'authenticated', 'authenticated', 't23.11@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a0000c-0000-0000-0000-00000000000c', 'authenticated', 'authenticated', 't23.12@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a0000d-0000-0000-0000-00000000000d', 'authenticated', 'authenticated', 't23.13@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a0000e-0000-0000-0000-00000000000e', 'authenticated', 'authenticated', 't23.14@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '23a0000f-0000-0000-0000-00000000000f', 'authenticated', 'authenticated', 't23.15@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, is_admin, suspended_at, whatsapp, instagram)
values
  ('23a00001-0000-0000-0000-000000000001', 'T23 Subject', true, array['Afrobeats', 'Gospel']::text[], array['friends', 'meet_someone']::text[], false, false, null, '+2348012345601', 't23_subject'),
  ('23a00002-0000-0000-0000-000000000002', 'T23 Connected Person', true, array['Afrobeats']::text[], array['friends']::text[], false, false, null, '+2348012345602', 't23_connected'),
  ('23a00003-0000-0000-0000-000000000003', 'T23 Passed Person', true, array[]::text[], '{}'::text[], false, false, null, null, null),
  ('23a00004-0000-0000-0000-000000000004', 'T23 Blocked Person', true, array[]::text[], '{}'::text[], false, false, null, null, null),
  ('23a00005-0000-0000-0000-000000000005', 'u23unnamed', false, array[]::text[], '{}'::text[], false, false, null, null, null),
  ('23a00006-0000-0000-0000-000000000006', 'T23 Artist Owner', true, array[]::text[], '{}'::text[], false, false, null, null, null),
  ('23a00007-0000-0000-0000-000000000007', 'T23 Admin', true, array[]::text[], '{}'::text[], false, true, null, null, null),
  ('23a00008-0000-0000-0000-000000000008', 'T23 Admin Two', true, array[]::text[], '{}'::text[], false, false, null, null, null),
  ('23a00009-0000-0000-0000-000000000009', 'T23 Suspended', true, array[]::text[], '{}'::text[], false, false, now(), null, null),
  ('23a0000c-0000-0000-0000-00000000000c', 'T23 Reported Person', true, array[]::text[], '{}'::text[], false, false, null, null, null),
  ('23a0000d-0000-0000-0000-00000000000d', 'T23 Taken Down Artist', true, array[]::text[], '{}'::text[], false, false, null, null, null),
  ('23a0000e-0000-0000-0000-00000000000e', 'T23 Reported Track Artist', true, array[]::text[], '{}'::text[], false, false, null, null, null),
  ('23a0000f-0000-0000-0000-00000000000f', 'T23 Taken Down Photo', true, array[]::text[], '{}'::text[], false, false, null, null, null);

-- W joins through X's own member link, which a trigger made when X's profile was
-- inserted.
insert into public.profiles
  (id, display_name, display_name_set, genres, intents, referred_by_link)
values
  ('23a0000b-0000-0000-0000-00000000000b', 'T23 Joiner', true, array[]::text[], '{}'::text[],
   (select l.id from public.referral_links l where l.owner_id = '23a00001-0000-0000-0000-000000000001' and l.kind = 'member'));

-- The campus has other admins in real life. For the last-admin rule this test has
-- to be the only one; the rollback puts them back.
update public.profiles set is_admin = false where is_admin and id <> '23a00007-0000-0000-0000-000000000007';

insert into public.artists (id, artist_name) values ('23a00006-0000-0000-0000-000000000006', 'T23 Act');

insert into public.tracks
  (id, artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status)
values
  ('23c00001-0000-0000-0000-000000000001', '23a00006-0000-0000-0000-000000000006', 'T23 Track One', 'Gospel', '23a00006-0000-0000-0000-000000000006/' || gen_random_uuid()::text || '.mp3', 1024, now(), 'published'),
  ('23c00002-0000-0000-0000-000000000002', '23a00006-0000-0000-0000-000000000006', 'T23 Track Two', 'Gospel', '23a00006-0000-0000-0000-000000000006/' || gen_random_uuid()::text || '.mp3', 1024, now(), 'removed');

insert into public.artist_applications (user_id, artist_name, status, decided_at)
values ('23a00006-0000-0000-0000-000000000006', 'T23 Act', 'approved', now());

-- Under moderation. G1: an open report about the person. G2: a takedown of a track
-- in force. G3: an open report about a TRACK. G4: a takedown of a PHOTO in force.
insert into public.artists (id, artist_name)
values ('23a0000d-0000-0000-0000-00000000000d', 'T23 G2 Act'), ('23a0000e-0000-0000-0000-00000000000e', 'T23 G3 Act');

insert into public.tracks
  (id, artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status)
values
  ('23c00003-0000-0000-0000-000000000003', '23a0000d-0000-0000-0000-00000000000d', 'T23 Track Three', 'Gospel', '23a0000d-0000-0000-0000-00000000000d/' || gen_random_uuid()::text || '.mp3', 1024, now(), 'taken_down'),
  ('23c00004-0000-0000-0000-000000000004', '23a0000e-0000-0000-0000-00000000000e', 'T23 Track Four', 'Gospel', '23a0000e-0000-0000-0000-00000000000e/' || gen_random_uuid()::text || '.mp3', 1024, now(), 'published');

insert into public.profile_photos (id, user_id, position, visibility)
values ('23f00004-0000-0000-0000-000000000004', '23a0000f-0000-0000-0000-00000000000f', 1, 'taken_down');

insert into public.reports (reporter_id, item_type, subject_id, track_id, reason)
values
  ('23a00002-0000-0000-0000-000000000002', 'person', '23a0000c-0000-0000-0000-00000000000c', null, 'harassment'),
  ('23a00002-0000-0000-0000-000000000002', 'track', '23a0000e-0000-0000-0000-00000000000e', '23c00004-0000-0000-0000-000000000004', 'spam');

insert into public.takedowns (item_type, track_id, photo_id, owner_id, snapshot_path, previous_value)
values
  ('track', '23c00003-0000-0000-0000-000000000003', null, '23a0000d-0000-0000-0000-00000000000d', 'x/t3.mp3', 'published'),
  ('photo', null, '23f00004-0000-0000-0000-000000000004', '23a0000f-0000-0000-0000-00000000000f', 'x/p4.webp', 'everyone');

-- X's own rows
insert into public.pinned_songs (user_id, position, title, artist)
values ('23a00001-0000-0000-0000-000000000001', 1, 'T23 Song A', 'T23 Artist A'), ('23a00001-0000-0000-0000-000000000001', 2, 'T23 Song B', 'T23 Artist B');

insert into public.profile_photos (user_id, position, visibility)
values ('23a00001-0000-0000-0000-000000000001', 1, 'everyone'), ('23a00001-0000-0000-0000-000000000001', 2, 'matches');

insert into public.track_plays (user_id, track_id)
values ('23a00001-0000-0000-0000-000000000001', '23c00001-0000-0000-0000-000000000001'), ('23a00001-0000-0000-0000-000000000001', '23c00001-0000-0000-0000-000000000001'), ('23a00001-0000-0000-0000-000000000001', '23c00002-0000-0000-0000-000000000002');

insert into public.saved_tracks (user_id, track_id)
values ('23a00001-0000-0000-0000-000000000001', '23c00001-0000-0000-0000-000000000001'), ('23a00001-0000-0000-0000-000000000001', '23c00002-0000-0000-0000-000000000002'), ('23a00002-0000-0000-0000-000000000002', '23c00001-0000-0000-0000-000000000001');

insert into public.artist_follows (user_id, artist_id) values ('23a00001-0000-0000-0000-000000000001', '23a00006-0000-0000-0000-000000000006');

insert into public.ambient_taps (user_id, track_id) values ('23a00001-0000-0000-0000-000000000001', '23c00001-0000-0000-0000-000000000001');

insert into public.app_events (user_id, name, detail)
values ('23a00001-0000-0000-0000-000000000001', 'active_day', null), ('23a00001-0000-0000-0000-000000000001', 'handle_tapped', 'whatsapp');

-- Decisions: X and Y said hi to each other (a connection), X passed on Z, and Z
-- said hi to X, who passed (not a connection).
insert into public.match_decisions (viewer_id, candidate_id, decision)
values
  ('23a00001-0000-0000-0000-000000000001', '23a00002-0000-0000-0000-000000000002', 'hi'),
  ('23a00002-0000-0000-0000-000000000002', '23a00001-0000-0000-0000-000000000001', 'hi'),
  ('23a00001-0000-0000-0000-000000000001', '23a00003-0000-0000-0000-000000000003', 'pass'),
  ('23a00003-0000-0000-0000-000000000003', '23a00001-0000-0000-0000-000000000001', 'hi');

insert into public.blocks (blocker_id, blocked_id)
values ('23a00001-0000-0000-0000-000000000001', '23a00004-0000-0000-0000-000000000004'), ('23a00001-0000-0000-0000-000000000001', '23a00005-0000-0000-0000-000000000005');

insert into public.reports (reporter_id, item_type, subject_id, reason, details)
values ('23a00001-0000-0000-0000-000000000001', 'person', '23a00002-0000-0000-0000-000000000002', 'spam_scam', 'T23-SECRET-DETAIL');

insert into public.pinned_songs (user_id, position, title, artist)
values ('23a00002-0000-0000-0000-000000000002', 1, 'T23 Y Song', 'T23 Y Artist');

-- X made two invite codes: one nobody used, one Y used.
insert into public.invites (code, created_by, used_by, used_at, is_bootstrap)
values
  ('OHUN-T23X-UNUSED-0001', '23a00001-0000-0000-0000-000000000001', null, null, false),
  ('OHUN-T23X-USED-0002', '23a00001-0000-0000-0000-000000000001', '23a00002-0000-0000-0000-000000000002', now(), false);

-- A campaign link an admin touched.
insert into public.referral_links (slug, kind, label, owner_id, max_joins, active, updated_by)
values ('t23-campaign', 'campaign', 'T23 Campaign', null, 10, true, '23a00007-0000-0000-0000-000000000007');


create table public._fixture (k text primary key, v text not null);

grant select on public._fixture to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04, 09, 11, 12, 13 and 14.
-- ---------------------------------------------------------------------------
drop table if exists public._role_probe;

create table public._role_probe (
  case_name text primary key,
  outcome text not null,
  detail text
);

grant insert, update, select on public._role_probe to anon, authenticated;

create or replace function public._probe(p_case text, p_sql text)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  begin
    execute p_sql;

    insert into public._role_probe (case_name, outcome, detail)
    values (p_case, 'ok',
      'caller=' || coalesce((select auth.uid())::text, 'anon'))
    on conflict (case_name) do update
      set outcome = excluded.outcome, detail = excluded.detail;
  exception
    -- ASSERT_FAILURE is excluded from OTHERS. Nothing here raises P0004,
    -- but the harness must not depend on that.
    when assert_failure then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?'))
      on conflict (case_name) do update
        set outcome = excluded.outcome, detail = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?'))
      on conflict (case_name) do update
        set outcome = excluded.outcome, detail = excluded.detail;
  end;
end;
$$;

create or replace function public._probe_count(p_case text, p_sql text)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_count bigint;
begin
  begin
    execute format('select count(*) from (%s) t', p_sql) into v_count;

    insert into public._role_probe (case_name, outcome, detail)
    values (p_case, v_count::text,
      'caller=' || coalesce((select auth.uid())::text, 'anon'))
    on conflict (case_name) do update
      set outcome = excluded.outcome, detail = excluded.detail;
  exception
    when assert_failure then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?'))
      on conflict (case_name) do update
        set outcome = excluded.outcome, detail = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?'))
      on conflict (case_name) do update
        set outcome = excluded.outcome, detail = excluded.detail;
  end;
end;
$$;

create or replace function public._probe_value(p_case text, p_sql text)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_value text;
begin
  begin
    execute p_sql into v_value;

    insert into public._role_probe (case_name, outcome, detail)
    values (p_case, coalesce(v_value, '<null>'),
      'caller=' || coalesce((select auth.uid())::text, 'anon'))
    on conflict (case_name) do update
      set outcome = excluded.outcome, detail = excluded.detail;
  exception
    when assert_failure then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?'))
      on conflict (case_name) do update
        set outcome = excluded.outcome, detail = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?'))
      on conflict (case_name) do update
        set outcome = excluded.outcome, detail = excluded.detail;
  end;
end;
$$;

grant execute on function public._probe(text, text) to anon, authenticated;
grant execute on function public._probe_count(text, text) to anon, authenticated;
grant execute on function public._probe_value(text, text) to anon, authenticated;


create or replace function public._xj(p_k text)
returns jsonb
language sql
stable
as $$ select v::jsonb from public._fixture where k = p_k $$;

grant execute on function public._xj(text) to anon, authenticated;
reset role;
insert into public._fixture (k, v)
select 'x_link', coalesce((select count(*) from public.referral_links where owner_id = '23a00001-0000-0000-0000-000000000001' and kind = 'member')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'ar_links_before', coalesce((select count(*) from public.referral_links where owner_id = '23a00006-0000-0000-0000-000000000006')::text, '<null>');
insert into public._fixture (k, v)
select 'ar_link_ids', string_agg(l.id::text, ',') from public.referral_links l where l.owner_id = '23a00006-0000-0000-0000-000000000006';
insert into public._fixture (k, v)
select 'x_link_id', l.id::text from public.referral_links l where l.owner_id = '23a00001-0000-0000-0000-000000000001' and l.kind = 'member';
set local request.jwt.claims =
  '{"sub":"23a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('ex_keys', $sql$
  select string_agg(k, ',' order by k collate "C") from jsonb_object_keys(public.export_my_data()) k
$sql$);
set local request.jwt.claims =
  '{"sub":"23a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
insert into public._fixture (k, v) select 'x_export', public.export_my_data()::text;
set local request.jwt.claims =
  '{"sub":"23a00002-0000-0000-0000-000000000002","role":"authenticated"}';
reset role;
insert into public._fixture (k, v) select 'y_export', public.export_my_data()::text;
set local request.jwt.claims =
  '{"sub":"23a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
insert into public._fixture (k, v) select 'ar_export', public.export_my_data()::text;
set local request.jwt.claims =
  '{"sub":"23a00009-0000-0000-0000-000000000009","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ex_suspended', $sql$
  select public.export_my_data()
$sql$);
set local request.jwt.claims =
  '{"sub":"23a0000a-0000-0000-0000-00000000000a","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ex_no_profile', $sql$
  select public.export_my_data()
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('ex_anon', $sql$
  select public.export_my_data()
$sql$);
set local request.jwt.claims =
  '{"sub":"23a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('del_lower', $sql$
  select public.delete_my_account('delete')
$sql$);
select public._probe('del_null', $sql$
  select public.delete_my_account(null)
$sql$);
select public._probe('del_blank', $sql$
  select public.delete_my_account('   ')
$sql$);
select public._probe('prep_wrong', $sql$
  select public.prepare_account_deletion('no')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'x_still_there', coalesce((select count(*) from public.profiles where id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a00009-0000-0000-0000-000000000009","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('del_suspended', $sql$
  select public.delete_my_account('DELETE')
$sql$);
select public._probe('prep_suspended', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
set local request.jwt.claims =
  '{"sub":"23a0000a-0000-0000-0000-00000000000a","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('del_no_profile', $sql$
  select public.delete_my_account('DELETE')
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('del_anon', $sql$
  select public.delete_my_account('DELETE')
$sql$);
select public._probe('prep_anon', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
set local request.jwt.claims =
  '{"sub":"23a0000c-0000-0000-0000-00000000000c","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('g1_prep_open', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
select public._probe('g1_del_open', $sql$
  select public.delete_my_account('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'g1_still', coalesce((select count(*) from public.profiles where id = '23a0000c-0000-0000-0000-00000000000c')::text, '<null>');
update public.reports set status = 'dismissed', closed_at = now() where subject_id = '23a0000c-0000-0000-0000-00000000000c';
set local request.jwt.claims =
  '{"sub":"23a0000c-0000-0000-0000-00000000000c","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('g1_del_dismissed', $sql$
  select public.delete_my_account('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'g1_gone', coalesce((select count(*) from public.profiles where id = '23a0000c-0000-0000-0000-00000000000c')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a0000d-0000-0000-0000-00000000000d","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('g2_prep_takedown', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
select public._probe('g2_del_takedown', $sql$
  select public.delete_my_account('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'g2_tracks_kept', coalesce((select count(*) from public.tracks where artist_id = '23a0000d-0000-0000-0000-00000000000d')::text, '<null>');
update public.takedowns set reversed_at = now() where owner_id = '23a0000d-0000-0000-0000-00000000000d';
set local request.jwt.claims =
  '{"sub":"23a0000d-0000-0000-0000-00000000000d","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('g2_prep_reversed', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
select public._probe('g2_del_reversed', $sql$
  select public.delete_my_account('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'g2_gone', coalesce((select count(*) from public.profiles where id = '23a0000d-0000-0000-0000-00000000000d')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a0000e-0000-0000-0000-00000000000e","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('g3_prep_track_report', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
select public._probe('g3_del_track_report', $sql$
  select public.delete_my_account('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'g3_tracks_kept', coalesce((select count(*) from public.tracks where artist_id = '23a0000e-0000-0000-0000-00000000000e')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a0000f-0000-0000-0000-00000000000f","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('g4_prep_photo', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
select public._probe('g4_del_photo', $sql$
  select public.delete_my_account('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'g4_still', coalesce((select count(*) from public.profiles where id = '23a0000f-0000-0000-0000-00000000000f')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('adm_prep_last', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
select public._probe('adm_del_last', $sql$
  select public.delete_my_account('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'adm_still_there', coalesce((select count(*) from public.profiles where id = '23a00007-0000-0000-0000-000000000007')::text, '<null>');
update public.profiles set is_admin = true where id = '23a00008-0000-0000-0000-000000000008';
set local request.jwt.claims =
  '{"sub":"23a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('adm_del_ok', $sql$
  select public.delete_my_account('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'adm_gone', coalesce((select count(*) from public.profiles where id = '23a00007-0000-0000-0000-000000000007')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'adm_auth_gone', coalesce((select count(*) from auth.users where id = '23a00007-0000-0000-0000-000000000007')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'adm2_admin', coalesce((select count(*) from public.profiles where id = '23a00008-0000-0000-0000-000000000008' and is_admin)::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'campaign_kept', coalesce((select (l.updated_by is null)::text from public.referral_links l where l.slug = 't23-campaign')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('adm2_del_last', $sql$
  select public.delete_my_account('DELETE')
$sql$);
set local request.jwt.claims =
  '{"sub":"23a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ar_prepare', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'ar_tracks_after_prepare', coalesce((select count(*) from public.tracks where artist_id = '23a00006-0000-0000-0000-000000000006')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'ar_row_after_prepare', coalesce((select count(*) from public.artists where id = '23a00006-0000-0000-0000-000000000006')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('ar_is_artist_after_prepare', $sql$
  select public.is_artist()::text
$sql$);
select public._probe('ar_prepare_twice', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'x_plays_after_prepare', coalesce((select count(*) from public.track_plays where user_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ar_delete', $sql$
  select public.delete_my_account('DELETE')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'ar_auth', coalesce((select count(*) from auth.users where id = '23a00006-0000-0000-0000-000000000006')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'ar_artist', coalesce((select count(*) from public.artists where id = '23a00006-0000-0000-0000-000000000006')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'ar_profile', coalesce((select count(*) from public.profiles where id = '23a00006-0000-0000-0000-000000000006')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'ar_applications', coalesce((select count(*) from public.artist_applications where user_id = '23a00006-0000-0000-0000-000000000006')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'ar_links_after', coalesce((select count(*) from public.referral_links where id::text = any (string_to_array((select v from public._fixture where k = 'ar_link_ids'), ',')))::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_plays_after_artist', coalesce((select count(*) from public.track_plays where user_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_saves_after_artist', coalesce((select count(*) from public.saved_tracks where user_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_follows_after_artist', coalesce((select count(*) from public.artist_follows where user_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_taps_after_artist', coalesce((select count(*) from public.ambient_taps where user_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'y_saves_after_artist', coalesce((select count(*) from public.saved_tracks where user_id = '23a00002-0000-0000-0000-000000000002')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'y_still_there', coalesce((select count(*) from public.profiles where id = '23a00002-0000-0000-0000-000000000002')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_pinned_untouched', coalesce((select count(*) from public.pinned_songs where user_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('x_prepare', $sql$
  select public.prepare_account_deletion('DELETE')
$sql$);
select public._probe('x_delete', $sql$
  select public.delete_my_account('  DELETE  ')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'x_auth', coalesce((select count(*) from auth.users where id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_profile', coalesce((select count(*) from public.profiles where id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_pinned', coalesce((select count(*) from public.pinned_songs where user_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_photos', coalesce((select count(*) from public.profile_photos where user_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_decisions', coalesce((select count(*) from public.match_decisions where viewer_id = '23a00001-0000-0000-0000-000000000001' or candidate_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_blocks', coalesce((select count(*) from public.blocks where blocker_id = '23a00001-0000-0000-0000-000000000001' or blocked_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_report_left', coalesce((select count(*) || '|' || coalesce(min(status), '') || '|' || coalesce(bool_and(reporter_id is null)::text, '') from public.reports where subject_id = '23a00002-0000-0000-0000-000000000002' and (reporter_id is null or reporter_id = '23a00001-0000-0000-0000-000000000001'))::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_events', coalesce((select count(*) from public.app_events where user_id = '23a00001-0000-0000-0000-000000000001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_link_after', coalesce((select count(*) from public.referral_links where id::text = (select v from public._fixture where k = 'x_link_id'))::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_unused_invite', coalesce((select count(*) from public.invites where code = 'OHUN-T23X-UNUSED-0001')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'x_used_invite', coalesce((select count(*) from public.invites where code = 'OHUN-T23X-USED-0002' and created_by is null and used_by is not null)::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'w_member', coalesce((select count(*) from public.profiles where id = '23a0000b-0000-0000-0000-00000000000b')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'w_unattributed', coalesce((select (referred_by_link is null)::text from public.profiles where id = '23a0000b-0000-0000-0000-00000000000b')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'others_intact', coalesce((select count(*) from public.profiles where id in ('23a00002-0000-0000-0000-000000000002', '23a00003-0000-0000-0000-000000000003', '23a00004-0000-0000-0000-000000000004', '23a00005-0000-0000-0000-000000000005', '23a0000b-0000-0000-0000-00000000000b'))::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'y_pinned_intact', coalesce((select count(*) from public.pinned_songs where user_id = '23a00002-0000-0000-0000-000000000002')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"23a00002-0000-0000-0000-000000000002","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('y_connections_after', $sql$
  select * from public.my_connections()
$sql$);
set local request.jwt.claims =
  '{"sub":"23a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('x_second_delete', $sql$
  select public.delete_my_account('DELETE')
$sql$);
select public._probe('x_export_after', $sql$
  select public.export_my_data()
$sql$);
set local request.jwt.claims =
  '{"sub":"23a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('queue_after_reporter_gone', $sql$
  select count(*) from public.admin_reports_queue('open') q where q.subject_id = '23a00002-0000-0000-0000-000000000002'
$sql$);
reset role;
select public._probe('null_reporters_coexist', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, reason) values (null, 'person', '23a00003-0000-0000-0000-000000000003', 'harassment'), (null, 'person', '23a00003-0000-0000-0000-000000000003', 'harassment')
$sql$);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ex_keys'),
  'about,ambient_taps,app_events,artist,artist_applications,blocks,connections,decisions,exported_at,follows,photos,pinned_songs,plays,profile,reports,saves,taste',
  'the export has exactly the promised sections'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', public._xj('x_export') #>> '{profile,display_name}', public._xj('x_export') #>> '{profile,email}', public._xj('x_export') #>> '{profile,whatsapp}', public._xj('x_export') #>> '{profile,instagram}')))::text,
  'T23 Subject|t23.1@example.edu|+2348012345601|t23_subject',
  'the profile section holds their own name, email and handles'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', public._xj('x_export') #>> '{taste,genres}', public._xj('x_export') #>> '{taste,intents}')))::text,
  '["Afrobeats", "Gospel"]|["friends", "meet_someone"]',
  'taste is their genres and intents'
);

insert into _tap (line)
select is(
  ((select concat_ws('/', jsonb_array_length(public._xj('x_export') -> 'pinned_songs'), jsonb_array_length(public._xj('x_export') -> 'photos'), jsonb_array_length(public._xj('x_export') -> 'saves'), jsonb_array_length(public._xj('x_export') -> 'follows'), jsonb_array_length(public._xj('x_export') -> 'decisions'))))::text,
  '2/2/2/1/2',
  'pinned songs, photos, saves, follows and decisions are all there'
);

insert into _tap (line)
select is(
  ((select concat_ws('/', public._xj('x_export') #>> '{plays,total}', public._xj('x_export') #>> '{plays,included}', jsonb_array_length(public._xj('x_export') -> 'plays' -> 'newest_first'), public._xj('x_export') #>> '{ambient_taps,total}', public._xj('x_export') #>> '{app_events,total}')))::text,
  '3/3/3/1/2',
  'plays say their total, how many are included and the rows; taps and events are counted'
);

insert into _tap (line)
select is(
  ((select jsonb_array_length(public._xj('x_export') -> 'connections') || '|' || (public._xj('x_export') #>> '{connections,0,display_name}')))::text,
  '1|T23 Connected Person',
  'one connection: the mutual say-hi, by display name; the person X passed on is not one'
);

insert into _tap (line)
select is(
  ((select string_agg(e ->> 'display_name', ',' order by e ->> 'display_name') from jsonb_array_elements(public._xj('x_export') -> 'blocks') e))::text,
  'A member,T23 Blocked Person',
  'the people they blocked appear by name, and ''A member'' where no name was chosen'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', (select string_agg(k, ',' order by k) from jsonb_object_keys(public._xj('x_export') #> '{connections,0}') k), (select string_agg(k, ',' order by k) from jsonb_object_keys(public._xj('x_export') #> '{blocks,0}') k), (select string_agg(k, ',' order by k) from jsonb_object_keys(public._xj('x_export') #> '{decisions,0}') k))))::text,
  'connected_at,display_name|blocked_at,display_name,lifted_at|decided_at,decision',
  'a connection is a name and a date, a block a name and dates, and a decision carries no identity'
);

insert into _tap (line)
select is(
  ((select jsonb_array_length(public._xj('x_export') -> 'reports') || '|' || (select string_agg(k, ',' order by k) from jsonb_object_keys(public._xj('x_export') #> '{reports,0}') k) || '|' || (public._xj('x_export') #>> '{reports,0,reason}')))::text,
  '1|about,filed_at,reason,status|spam_scam',
  'a report is its type, reason, date and status: no details and no subject'
);

insert into _tap (line)
select is(
  ((select jsonb_typeof(public._xj('x_export') -> 'artist')))::text,
  'null',
  'a member who is not an artist has a null artist section'
);

insert into _tap (line)
select is(
  ((select (public._xj('x_export')::text !~ '23a0000')))::text,
  'true',
  'no user id appears anywhere in the file'
);

insert into _tap (line)
select is(
  ((select (public._xj('x_export')::text !~ '(\+2348012345602|t23_connected|t23\.2@|T23-SECRET-DETAIL|T23 Passed Person|u23unnamed|T23 Artist Owner|T23 Admin)')))::text,
  'true',
  'nobody else''s handle, email, report text, unchosen name or private name is in the file'
);

insert into _tap (line)
select is(
  ((select (public._xj('y_export') #>> '{profile,display_name}') || '|' || (public._xj('y_export') #>> '{connections,0,display_name}')))::text,
  'T23 Connected Person|T23 Subject',
  'the other side''s export is their own, with the subject as a display name'
);

insert into _tap (line)
select is(
  ((select (public._xj('y_export')::text !~ '(\+2348012345601|t23_subject|t23\.1@|T23 Admin)')))::text,
  'true',
  'the connected person''s file does not hold the subject''s handles or email'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', public._xj('ar_export') #>> '{artist,artist_name}', jsonb_array_length(public._xj('ar_export') #> '{artist,tracks}'), (select string_agg(k, ',' order by k) from jsonb_object_keys(public._xj('ar_export') #> '{artist,tracks,0}') k))))::text,
  'T23 Act|2|genre,published_at,status,title',
  'an artist''s file holds the page and the tracks, without the audio path or the size'
);

insert into _tap (line)
select is(
  ((select (public._xj('ar_export') #>> '{artist_applications,0,status}') || '|' || (select string_agg(k, ',' order by k) from jsonb_object_keys(public._xj('ar_export') #> '{artist_applications,0}') k)))::text,
  'approved|applied_at,artist_name,decided_at,status',
  'the application is there without who decided it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ex_suspended'),
  'P0031',
  'a suspended member cannot export: not_a_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ex_no_profile'),
  'P0031',
  'signed in with no profile: not_a_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ex_anon'),
  '42501',
  'signed out: no execute privilege'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_lower'),
  'P0071',
  '''delete'' in lower case is not DELETE: confirmation_required'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_null'),
  'P0071',
  'a null confirmation is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_blank'),
  'P0071',
  'a blank confirmation is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'prep_wrong'),
  'P0071',
  'the prepare step needs the word too'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_still_there'),
  '1',
  'none of the refusals deleted anything'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_suspended'),
  'P0031',
  'a suspended member cannot delete: not_a_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'prep_suspended'),
  'P0031',
  'nor prepare'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_no_profile'),
  'P0031',
  'signed in with no profile: not_a_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_anon'),
  '42501',
  'signed out: no execute privilege on delete_my_account()'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'prep_anon'),
  '42501',
  'signed out: no execute privilege on prepare_account_deletion()'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g1_prep_open'),
  'P0072',
  'an OPEN report about the person blocks prepare: account_under_review'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g1_del_open'),
  'P0072',
  'and blocks the delete'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'g1_still'),
  '1',
  'and they are still there'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g1_del_dismissed'),
  'ok',
  'once the report is dismissed, the delete goes through'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'g1_gone'),
  '0',
  'and they are gone'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g2_prep_takedown'),
  'P0072',
  'a takedown still in force blocks prepare'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g2_del_takedown'),
  'P0072',
  'and blocks the delete'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'g2_tracks_kept'),
  '1',
  'and prepare did NOT delete their tracks before refusing'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g2_prep_reversed'),
  'ok',
  'once the takedown is reversed, prepare goes through'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g2_del_reversed'),
  'ok',
  'and so does the delete'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'g2_gone'),
  '0',
  'and they are gone'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g3_prep_track_report'),
  'P0072',
  'an open report about one of their TRACKS blocks prepare'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g3_del_track_report'),
  'P0072',
  'and blocks the delete'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'g3_tracks_kept'),
  '1',
  'with the track still there'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g4_prep_photo'),
  'P0072',
  'a takedown of a PHOTO in force blocks prepare'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'g4_del_photo'),
  'P0072',
  'and blocks the delete'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'g4_still'),
  '1',
  'and they are still there'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'adm_prep_last'),
  'P0044',
  'the only admin cannot prepare to delete: last_admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'adm_del_last'),
  'P0044',
  'the only admin cannot delete: last_admin'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'adm_still_there'),
  '1',
  'and they are still there'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'adm_del_ok'),
  'ok',
  'with a second admin, the first can delete'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'adm_gone'),
  '0',
  'their profile is gone'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'adm_auth_gone'),
  '0',
  'and their auth user'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'adm2_admin'),
  '1',
  'the second admin is still an admin'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'campaign_kept'),
  'true',
  'a campaign link they touched stays, with their id blanked'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'adm2_del_last'),
  'P0044',
  'and now the second one is the last: last_admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_prepare'),
  'ok',
  'an artist can prepare'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'ar_tracks_after_prepare'),
  '0',
  'prepare deleted their tracks'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'ar_row_after_prepare'),
  '1',
  'and kept the artist row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_is_artist_after_prepare'),
  'true',
  'so is_artist() stays true while their files are removed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_prepare_twice'),
  'ok',
  'prepare is safe to repeat'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_plays_after_prepare'),
  '0',
  'other people''s plays of those tracks went with them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_delete'),
  'ok',
  'the artist can delete their account'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'ar_auth'),
  '0',
  'the auth user is gone'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'ar_artist'),
  '0',
  'and the artist'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'ar_profile'),
  '0',
  'and the profile'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'ar_applications'),
  '0',
  'and their application'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'ar_links_before'),
  '2',
  'they had two links, member and artist (checked before the delete)'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'ar_links_after'),
  '0',
  'and both were deleted rather than left owner-less'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_saves_after_artist'),
  '0',
  'people who saved their tracks lose those saves'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_follows_after_artist'),
  '0',
  'people who followed them lose the follow'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_taps_after_artist'),
  '0',
  'and the taps'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'y_saves_after_artist'),
  '0',
  '(a second listener''s too)'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'y_still_there'),
  '1',
  'while those people stay'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_pinned_untouched'),
  '2',
  'and keep everything else'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'x_prepare'),
  'ok',
  'an ordinary member can prepare (it changes nothing for them)'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'x_delete'),
  'ok',
  'and delete, with spaces around DELETE'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_auth'),
  '0',
  'the auth user is gone'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_profile'),
  '0',
  'and the profile'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_pinned'),
  '0',
  'pinned songs'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_photos'),
  '0',
  'photo slots'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_decisions'),
  '0',
  'decisions in BOTH directions, including what others decided about them'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_blocks'),
  '0',
  'blocks'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_report_left'),
  '1|open|true',
  'the report they filed is still in the queue, still open, with no reporter'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_events'),
  '0',
  'app events'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_link'),
  '1',
  'they had a member link (checked before the delete)'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_link_after'),
  '0',
  'and it was deleted rather than left owner-less'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_unused_invite'),
  '0',
  'an invite code nobody used is gone'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'x_used_invite'),
  '1',
  'an invite code somebody used stays, with no owner'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'w_member'),
  '1',
  'the person who joined through their link is still a member'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'w_unattributed'),
  'true',
  'with no attribution'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'others_intact'),
  '5',
  'everybody else is untouched'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'y_pinned_intact'),
  '1',
  'and so is their data'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'y_connections_after'),
  '0',
  'the connection is gone from the other person''s list'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'x_second_delete'),
  'P0031',
  'a second delete is refused: there is nobody left'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'x_export_after'),
  'P0031',
  'and so is an export'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_after_reporter_gone'),
  '1',
  'the manager queue still shows the item their report was about'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'null_reporters_coexist'),
  'ok',
  'two open reports with no reporter on the same item do not collide'
);

insert into _tap (line)
select is(
  ((select is_nullable from information_schema.columns where table_schema = 'public' and table_name = 'reports' and column_name = 'reporter_id'))::text,
  'YES',
  'reports.reporter_id is nullable'
);

insert into _tap (line)
select is(
  ((select string_agg(c.confdeltype::text, ',') from pg_constraint c where c.conrelid = 'public.reports'::regclass and c.contype = 'f' and c.confrelid = 'public.profiles'::regclass and (select a.attnum from pg_attribute a where a.attrelid = 'public.reports'::regclass and a.attname = 'reporter_id') = any (c.conkey)))::text,
  'n',
  'and has exactly one foreign key to profiles, ON DELETE SET NULL'
);

insert into _tap (line)
select * from finish();

-- The results. This raises on purpose: the message is the transcript, and the
-- exception aborts the transaction so nothing above is committed.
do $$
begin
  raise exception E'\n%',
    (select string_agg(line, E'\n' order by n) from _tap);
end
$$;
