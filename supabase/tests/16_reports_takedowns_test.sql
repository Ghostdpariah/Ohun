-- pgTAP: reports, takedowns and the manager surface (0030).
--
-- RUN THIS AFTER 0030. Against a database without it every assertion fails
-- (42883 no such function, 42P01 no such table).
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: the fixture members, artists, tracks, photos, reports,
-- takedowns and blocks, the referral links the 0016 triggers create, the probe
-- tables and the temp table. Nothing is kept. That RAISE is also how the
-- results reach you: the SQL Editor shows only the last statement's result, so
-- every assertion appends a line to a temp table and the exception message
-- carries the whole transcript.
--
-- Any line starting "not ok" is a failure, and the line after it says which.
--
-- MUST run inside a transaction. This file writes auth.users, profiles,
-- artists, tracks, photos, reports and takedowns, and uses SET LOCAL ROLE,
-- which outside a transaction is silently lost, so every assertion would pass
-- for the wrong reason.
--
-- HOW IT IS BUILT. The same shape as test 15: every case is a PROBE that runs as
-- a named role and records 'ok', a SQLSTATE, a count or a value, and the
-- assertions read those back at the end as the owner. Reports, takedowns and
-- suspensions have no client grants, so anything the owner has to look at (a
-- row's reporter, a takedown's snapshot) is read AS THE OWNER into
-- public._fixture at the moment it is true, and asserted from there.
--
-- WHAT THE QUEUE IS COMPARED TO. admin_reports_queue() returns every open
-- report in the whole database, and the dev database may hold real ones, so
-- every queue assertion selects ONE named T16 fixture by label and never
-- counts the queue's size.
--
-- What this file does NOT test, and why
--
--   * The storage policies (avatars_delete_own refusing a taken-down photo's
--     file, the audio read policy following the tracks policy). A storage.objects
--     fixture cannot be cleaned up (protect_delete, docs/SECURITY.md lesson 8).
--     can_view_photo() and the tracks policy, which those policies call, are
--     asserted directly.
--   * That reports are returned to nobody but an admin in SQL. That is a
--     statement about what no function returns, which the catalog assertion
--     covers for argument and column names; it cannot cover a future function.
--   * Suspension. It is test 17.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(155);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   A, B, C   members. A and C report; B is the person reported, with five
--             photos (Everyone, Matches, Hidden, Everyone, Matches)
--   T         an artist with three published tracks and one removed
--   M, M2     managers. M2 is also an artist, so there is a manager to report
--   AD        an admin
--   L         a listener
--   T2, T3    artists. M and A are blocked from T2; T3 is for also_block
--   NM        signed in, NO profile
-- ---------------------------------------------------------------------------
delete from public.referral_links
 where owner_id in (
   '16a00001-0000-0000-0000-000000000001',
   '16a00002-0000-0000-0000-000000000002',
   '16a00003-0000-0000-0000-000000000003',
   '16a00004-0000-0000-0000-000000000004',
   '16a00005-0000-0000-0000-000000000005',
   '16a00006-0000-0000-0000-000000000006',
   '16a00007-0000-0000-0000-000000000007',
   '16a00008-0000-0000-0000-000000000008',
   '16a00009-0000-0000-0000-000000000009',
   '16a0000a-0000-0000-0000-00000000000a'
 );

delete from public.artists
 where id in (
   '16a00004-0000-0000-0000-000000000004',
   '16a00006-0000-0000-0000-000000000006',
   '16a00009-0000-0000-0000-000000000009',
   '16a0000a-0000-0000-0000-00000000000a'
 );

delete from auth.users
 where id in (
   '16a00001-0000-0000-0000-000000000001',
   '16a00002-0000-0000-0000-000000000002',
   '16a00003-0000-0000-0000-000000000003',
   '16a00004-0000-0000-0000-000000000004',
   '16a00005-0000-0000-0000-000000000005',
   '16a00006-0000-0000-0000-000000000006',
   '16a00007-0000-0000-0000-000000000007',
   '16a00008-0000-0000-0000-000000000008',
   '16a00009-0000-0000-0000-000000000009',
   '16a0000a-0000-0000-0000-00000000000a',
   '16b0000f-0000-0000-0000-00000000000f'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '16a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't16.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't16.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't16.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't16.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't16.5@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16a00006-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 't16.6@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16a00007-0000-0000-0000-000000000007', 'authenticated', 'authenticated', 't16.7@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16a00008-0000-0000-0000-000000000008', 'authenticated', 'authenticated', 't16.8@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16a00009-0000-0000-0000-000000000009', 'authenticated', 'authenticated', 't16.9@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16a0000a-0000-0000-0000-00000000000a', 'authenticated', 'authenticated', 't16.10@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '16b0000f-0000-0000-0000-00000000000f', 'authenticated', 'authenticated', 't16.99@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, is_admin)
values
  ('16a00001-0000-0000-0000-000000000001', 'T16 Alpha', true, array[]::text[], '{}'::text[], false, false),
  ('16a00002-0000-0000-0000-000000000002', 'T16 Bravo', true, array[]::text[], '{}'::text[], false, false),
  ('16a00003-0000-0000-0000-000000000003', 'T16 Charlie', true, array[]::text[], '{}'::text[], false, false),
  ('16a00004-0000-0000-0000-000000000004', 'T16 Radio Owner', true, array[]::text[], '{}'::text[], false, false),
  ('16a00005-0000-0000-0000-000000000005', 'T16 Manager', true, array[]::text[], '{}'::text[], true, false),
  ('16a00006-0000-0000-0000-000000000006', 'T16 Mgr Two', true, array[]::text[], '{}'::text[], true, false),
  ('16a00007-0000-0000-0000-000000000007', 'T16 Admin', true, array[]::text[], '{}'::text[], false, true),
  ('16a00008-0000-0000-0000-000000000008', 'T16 Listener', true, array[]::text[], '{}'::text[], false, false),
  ('16a00009-0000-0000-0000-000000000009', 'T16 Two Owner', true, array[]::text[], '{}'::text[], false, false),
  ('16a0000a-0000-0000-0000-00000000000a', 'T16 Three Owner', true, array[]::text[], '{}'::text[], false, false);

insert into public.artists (id, artist_name)
values
  ('16a00004-0000-0000-0000-000000000004', 'T16 Act'),
  ('16a00006-0000-0000-0000-000000000006', 'T16 Mgr Two Act'),
  ('16a00009-0000-0000-0000-000000000009', 'T16 Two Act'),
  ('16a0000a-0000-0000-0000-00000000000a', 'T16 Three Act');

insert into public.tracks
  (id, artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status)
select
  v.id::uuid, v.artist_id::uuid, v.title, 'Gospel',
  v.artist_id || '/' || gen_random_uuid()::text || '.mp3',
  1024, now(), v.status
from (values
  ('16c00001-0000-0000-0000-000000000001', '16a00004-0000-0000-0000-000000000004', 'T16 Track 1', 'published'),
  ('16c00002-0000-0000-0000-000000000002', '16a00004-0000-0000-0000-000000000004', 'T16 Track 2', 'published'),
  ('16c00003-0000-0000-0000-000000000003', '16a00004-0000-0000-0000-000000000004', 'T16 Track 3', 'published'),
  ('16c00004-0000-0000-0000-000000000004', '16a00004-0000-0000-0000-000000000004', 'T16 Removed', 'removed'),
  ('16c00021-0000-0000-0000-000000000021', '16a00006-0000-0000-0000-000000000006', 'T16 Mgr Track', 'published'),
  ('16c00031-0000-0000-0000-000000000031', '16a00009-0000-0000-0000-000000000009', 'T16 Two Track', 'published'),
  ('16c00041-0000-0000-0000-000000000041', '16a0000a-0000-0000-0000-00000000000a', 'T16 Three Track', 'published')
) as v (id, artist_id, title, status);

-- profile_photos has NO client grants (0022), so this runs as the owner. The ids
-- are explicit because `path` is GENERATED from user_id and id.
insert into public.profile_photos (id, user_id, position, visibility)
values
  ('16f00001-0000-0000-0000-000000000001', '16a00002-0000-0000-0000-000000000002', 1, 'everyone'),
  ('16f00002-0000-0000-0000-000000000002', '16a00002-0000-0000-0000-000000000002', 2, 'matches'),
  ('16f00003-0000-0000-0000-000000000003', '16a00002-0000-0000-0000-000000000002', 3, 'hidden'),
  ('16f00004-0000-0000-0000-000000000004', '16a00002-0000-0000-0000-000000000002', 4, 'everyone'),
  ('16f00007-0000-0000-0000-000000000007', '16a00002-0000-0000-0000-000000000002', 5, 'matches'),
  ('16f00005-0000-0000-0000-000000000005', '16a00004-0000-0000-0000-000000000004', 1, 'everyone'),
  ('16f00006-0000-0000-0000-000000000006', '16a00006-0000-0000-0000-000000000006', 1, 'everyone');

-- A has an offer for B and a mutual-hello row the connection handle comes from;
-- C has an offer for B. Inserted directly so the cases do not depend on a stack.
insert into public.match_offers (id, viewer_id, candidate_id, rank, score, reason)
values
  ('16e00001-0000-0000-0000-000000000001', '16a00001-0000-0000-0000-000000000001', '16a00002-0000-0000-0000-000000000002', 1, 1, 'T16 reason'),
  ('16e00002-0000-0000-0000-000000000002', '16a00003-0000-0000-0000-000000000003', '16a00002-0000-0000-0000-000000000002', 1, 1, 'T16 reason');

insert into public.match_decisions (id, viewer_id, candidate_id, decision)
values ('16d00001-0000-0000-0000-000000000001', '16a00001-0000-0000-0000-000000000001', '16a00002-0000-0000-0000-000000000002', 'hi');

-- T2 has blocked A, and M has blocked T2: neither can see T2's track unless a
-- report lets a manager through.
insert into public.blocks (blocker_id, blocked_id)
values ('16a00009-0000-0000-0000-000000000009', '16a00001-0000-0000-0000-000000000001'), ('16a00005-0000-0000-0000-000000000005', '16a00009-0000-0000-0000-000000000009');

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
    -- ASSERT_FAILURE is excluded from OTHERS. Nothing in 0029 raises P0004,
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


-- -- 0. Before any report. T2 blocked M and blocked A, so neither sees T2's track.
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('m_pre_t2_track', $sql$
  select 1 from public.tracks t where t.id = '16c00031-0000-0000-0000-000000000031'
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('a_pre_t2_track', $sql$
  select 1 from public.tracks t where t.id = '16c00031-0000-0000-0000-000000000031'
$sql$);

-- -- 1. file_report(): the refusals, in the order the function checks them
set local request.jwt.claims =
  '{"sub":"16b0000f-0000-0000-0000-00000000000f","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('fr_non_member', $sql$
  select public.file_report('artist', '16a00004-0000-0000-0000-000000000004'::uuid, 'spam_scam', null, false)
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('fr_bad_source', $sql$
  select public.file_report('banana', '16a00002-0000-0000-0000-000000000002'::uuid, 'harassment', null, false)
$sql$);
select public._probe('fr_track_reason_on_person', $sql$
  select public.file_report('artist', '16a00004-0000-0000-0000-000000000004'::uuid, 'hateful', null, false)
$sql$);
select public._probe('fr_person_reason_on_track', $sql$
  select public.file_report('track', '16c00001-0000-0000-0000-000000000001'::uuid, 'harassment', null, false)
$sql$);
select public._probe('fr_unknown_reason', $sql$
  select public.file_report('artist', '16a00004-0000-0000-0000-000000000004'::uuid, 'nonsense', null, false)
$sql$);
select public._probe('fr_other_no_text', $sql$
  select public.file_report('artist', '16a00004-0000-0000-0000-000000000004'::uuid, 'other', null, false)
$sql$);
select public._probe('fr_other_blank_text', $sql$
  select public.file_report('artist', '16a00004-0000-0000-0000-000000000004'::uuid, 'other', '   ', false)
$sql$);
select public._probe('fr_text_too_long', $sql$
  select public.file_report('artist', '16a00004-0000-0000-0000-000000000004'::uuid, 'spam_scam', 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx', false)
$sql$);
select public._probe('fr_invented_offer', $sql$
  select public.file_report('offer', '16efffff-0000-0000-0000-0000000000ff'::uuid, 'harassment', null, false)
$sql$);
select public._probe('fr_other_viewers_offer', $sql$
  select public.file_report('offer', '16e00002-0000-0000-0000-000000000002'::uuid, 'harassment', null, false)
$sql$);
select public._probe('fr_offer_id_as_connection', $sql$
  select public.file_report('connection', '16e00001-0000-0000-0000-000000000001'::uuid, 'harassment', null, false)
$sql$);
select public._probe('fr_removed_track', $sql$
  select public.file_report('track', '16c00004-0000-0000-0000-000000000004'::uuid, 'spam', null, false)
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('fr_self_artist_page', $sql$
  select public.file_report('artist', '16a00004-0000-0000-0000-000000000004'::uuid, 'spam_scam', null, false)
$sql$);
select public._probe('fr_self_track', $sql$
  select public.file_report('track', '16c00001-0000-0000-0000-000000000001'::uuid, 'spam', null, false)
$sql$);

-- -- 2. file_report(): the reports that land, and dedupe
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('fr_offer_ok', $sql$
  select public.file_report('offer', '16e00001-0000-0000-0000-000000000001'::uuid, 'harassment', '  keeps messaging me  ', false)::text
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rep_a_b', coalesce((select r.outcome from public._role_probe r where r.case_name = 'fr_offer_ok')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('fr_repeat', $sql$
  select public.file_report('offer', '16e00001-0000-0000-0000-000000000001'::uuid, 'spam_scam', null, false)::text
$sql$);
select public._probe_value('fr_via_connection', $sql$
  select public.file_report('connection', '16d00001-0000-0000-0000-000000000001'::uuid, 'harassment', null, false)::text
$sql$);
reset role;
insert into public._fixture (k, v)
select 'a_b_open', coalesce((select count(*) from public.reports r where r.reporter_id = '16a00001-0000-0000-0000-000000000001' and r.subject_id = '16a00002-0000-0000-0000-000000000002' and r.status = 'open')::text, '<null>');
insert into public._fixture (k, v)
select 'a_b_reason', coalesce((select r.reason from public.reports r where r.id = (select f.v from public._fixture f where f.k = 'rep_a_b')::uuid)::text, '<null>');
insert into public._fixture (k, v)
select 'a_b_details', coalesce((select r.details from public.reports r where r.id = (select f.v from public._fixture f where f.k = 'rep_a_b')::uuid)::text, '<null>');
insert into public._fixture (k, v)
select 'a_b_stored', coalesce((select (r.reporter_id = '16a00001-0000-0000-0000-000000000001' and r.subject_id = '16a00002-0000-0000-0000-000000000002' and r.item_type = 'person' and r.track_id is null and r.status = 'open' and r.closed_at is null) from public.reports r where r.id = (select f.v from public._fixture f where f.k = 'rep_a_b')::uuid)::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('fr_c_offer', $sql$
  select public.file_report('offer', '16e00002-0000-0000-0000-000000000002'::uuid, 'inappropriate_photos', null, false)::text
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rep_c_b', coalesce((select r.outcome from public._role_probe r where r.case_name = 'fr_c_offer')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('fr_c_track1', $sql$
  select public.file_report('track', '16c00001-0000-0000-0000-000000000001'::uuid, 'hateful', 'plays a song that is not theirs', false)::text
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('fr_a_track1', $sql$
  select public.file_report('track', '16c00001-0000-0000-0000-000000000001'::uuid, 'not_their_music', null, false)::text
$sql$);
select public._probe_value('fr_a_mgr_track', $sql$
  select public.file_report('track', '16c00021-0000-0000-0000-000000000021'::uuid, 'spam', null, false)::text
$sql$);
select public._probe_value('fr_a_m2', $sql$
  select public.file_report('artist', '16a00006-0000-0000-0000-000000000006'::uuid, 'harassment', null, false)::text
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('fr_l_artist', $sql$
  select public.file_report('artist', '16a00004-0000-0000-0000-000000000004'::uuid, 'spam_scam', null, false)::text
$sql$);
select public._probe_value('fr_l_t2track', $sql$
  select public.file_report('track', '16c00031-0000-0000-0000-000000000031'::uuid, 'spam', null, false)::text
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rep_l_t2', coalesce((select r.outcome from public._role_probe r where r.case_name = 'fr_l_t2track')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('fr_l_other_text', $sql$
  select public.file_report('track', '16c00002-0000-0000-0000-000000000002'::uuid, 'other', 'where is the original?', false)::text
$sql$);
reset role;
insert into public._fixture (k, v)
select 'l_blocks_t_before', coalesce((select count(*) from public.blocks b where b.blocker_id = '16a00008-0000-0000-0000-000000000008' and b.blocked_id = '16a00004-0000-0000-0000-000000000004')::text, '<null>');

-- -- 2b. also_block: one call, the report and the block
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('fr_block_person', $sql$
  select public.file_report('artist', '16a0000a-0000-0000-0000-00000000000a'::uuid, 'spam_scam', null, true)::text
$sql$);
reset role;
insert into public._fixture (k, v)
select 'a_t3_blocks', coalesce((select count(*) from public.blocks b where b.blocker_id = '16a00001-0000-0000-0000-000000000001' and b.blocked_id = '16a0000a-0000-0000-0000-00000000000a' and b.unblocked_at is null)::text, '<null>');
insert into public._fixture (k, v)
select 'a_t3_reports', coalesce((select count(*) from public.reports r where r.reporter_id = '16a00001-0000-0000-0000-000000000001' and r.subject_id = '16a0000a-0000-0000-0000-00000000000a' and r.status = 'open')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('fr_hidden_after_block', $sql$
  select public.file_report('artist', '16a0000a-0000-0000-0000-00000000000a'::uuid, 'spam_scam', null, false)
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('fr_block_track', $sql$
  select public.file_report('track', '16c00041-0000-0000-0000-000000000041'::uuid, 'spam', null, true)::text
$sql$);
reset role;
insert into public._fixture (k, v)
select 'c_t3_blocks', coalesce((select count(*) from public.blocks b where b.blocker_id = '16a00003-0000-0000-0000-000000000003' and b.blocked_id = '16a0000a-0000-0000-0000-00000000000a' and b.unblocked_at is null)::text, '<null>');

-- -- 3. Nothing returns a reporter, and nothing is readable by a client
set local request.jwt.claims =
  '{"sub":"16a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('c_select_reports', $sql$
  select 1 from public.reports limit 1
$sql$);
select public._probe('c_select_takedowns', $sql$
  select 1 from public.takedowns limit 1
$sql$);
select public._probe('c_select_suspensions', $sql$
  select 1 from public.suspensions limit 1
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('anon_file_report', $sql$
  select public.file_report('artist', '16a00004-0000-0000-0000-000000000004'::uuid, 'spam_scam', null, false)
$sql$);

-- -- 4. The queue: grouped by item, a count, no reporter
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('queue_non_manager', $sql$
  select 1 from public.admin_reports_queue('open') limit 1
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('queue_bad_view', $sql$
  select 1 from public.admin_reports_queue('weird') limit 1
$sql$);
select public._probe_count('q_b_rows', $sql$
  select 1 from public.admin_reports_queue('open') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_b_count', $sql$
  select q.report_count::text from public.admin_reports_queue('open') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_b_reasons', $sql$
  select jsonb_array_length(q.reasons)::text from public.admin_reports_queue('open') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_b_details', $sql$
  select q.details->>0 from public.admin_reports_queue('open') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_b_details_n', $sql$
  select jsonb_array_length(q.details)::text from public.admin_reports_queue('open') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_b_type', $sql$
  select q.item_type from public.admin_reports_queue('open') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_b_about_me', $sql$
  select q.about_me::text from public.admin_reports_queue('open') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_b_outcome', $sql$
  select coalesce(q.outcome, '<null>') from public.admin_reports_queue('open') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_tr1_count', $sql$
  select q.report_count::text from public.admin_reports_queue('open') q where q.label = 'T16 Track 1'
$sql$);
select public._probe_value('q_tr1_owner', $sql$
  select q.owner_name from public.admin_reports_queue('open') q where q.label = 'T16 Track 1'
$sql$);
select public._probe_value('q_tr1_status', $sql$
  select q.track_status from public.admin_reports_queue('open') q where q.label = 'T16 Track 1'
$sql$);
select public._probe_value('q_tr1_type', $sql$
  select q.item_type from public.admin_reports_queue('open') q where q.label = 'T16 Track 1'
$sql$);
select public._probe_count('q_closed_b_before', $sql$
  select 1 from public.admin_reports_queue('closed') q where q.label = 'T16 Bravo'
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('q_m2_about_me', $sql$
  select q.about_me::text from public.admin_reports_queue('open') q where q.label = 'T16 Mgr Two'
$sql$);

-- -- 5. Through an open report: the track, the photos
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('m_post_t2_track', $sql$
  select 1 from public.tracks t where t.id = '16c00031-0000-0000-0000-000000000031'
$sql$);
select public._probe_value('m_matches_photo', $sql$
  select public.can_view_photo('16a00002-0000-0000-0000-000000000002/16f00007-0000-0000-0000-000000000007.webp')::text
$sql$);
select public._probe_value('m_hidden_photo', $sql$
  select public.can_view_photo('16a00002-0000-0000-0000-000000000002/16f00003-0000-0000-0000-000000000003.webp')::text
$sql$);
select public._probe_count('m_person_photos', $sql$
  select 1 from public.report_person_photos('16a00002-0000-0000-0000-000000000002')
$sql$);
select public._probe_count('m_person_photos_hidden', $sql$
  select 1 from public.report_person_photos('16a00002-0000-0000-0000-000000000002') p where p.visibility = 'hidden'
$sql$);
select public._probe('m_photos_no_report', $sql$
  select 1 from public.report_person_photos('16a00008-0000-0000-0000-000000000008')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('m2_photos_about_self', $sql$
  select 1 from public.report_person_photos('16a00006-0000-0000-0000-000000000006')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('a_post_t2_track', $sql$
  select 1 from public.tracks t where t.id = '16c00031-0000-0000-0000-000000000031'
$sql$);
select public._probe_value('a_matches_photo', $sql$
  select public.can_view_photo('16a00002-0000-0000-0000-000000000002/16f00007-0000-0000-0000-000000000007.webp')::text
$sql$);
select public._probe('a_photos_non_manager', $sql$
  select 1 from public.report_person_photos('16a00002-0000-0000-0000-000000000002')
$sql$);

-- -- 6. take_down_track()
reset role;
insert into public.reports (reporter_id, item_type, subject_id, track_id, reason)
values ('16a00003-0000-0000-0000-000000000003', 'track', '16a00004-0000-0000-0000-000000000004', '16c00004-0000-0000-0000-000000000004', 'spam');
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('td_non_manager', $sql$
  select 1 from public.take_down_track('16c00001-0000-0000-0000-000000000001')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('td_no_open_report', $sql$
  select 1 from public.take_down_track('16c00003-0000-0000-0000-000000000003')
$sql$);
select public._probe('td_invented', $sql$
  select 1 from public.take_down_track('16cfffff-0000-0000-0000-0000000000ff')
$sql$);
select public._probe('td_removed_track', $sql$
  select 1 from public.take_down_track('16c00004-0000-0000-0000-000000000004')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('td_own_track', $sql$
  select 1 from public.take_down_track('16c00021-0000-0000-0000-000000000021')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('td_ok', $sql$
  select d.owner_email || '|' || d.item_label from public.take_down_track('16c00001-0000-0000-0000-000000000001') d
$sql$);
reset role;
insert into public._fixture (k, v)
select 'tr1_status', coalesce((select t.status from public.tracks t where t.id = '16c00001-0000-0000-0000-000000000001')::text, '<null>');
insert into public._fixture (k, v)
select 'tr1_takedown', coalesce((select count(*) from public.takedowns td where td.track_id = '16c00001-0000-0000-0000-000000000001' and td.reversed_at is null and td.item_type = 'track' and td.previous_value = 'published' and td.taken_down_by = '16a00005-0000-0000-0000-000000000005' and td.snapshot_path = (select t.audio_path from public.tracks t where t.id = '16c00001-0000-0000-0000-000000000001'))::text, '<null>');
insert into public._fixture (k, v)
select 'tr1_open_reports', coalesce((select count(*) from public.reports r where r.track_id = '16c00001-0000-0000-0000-000000000001' and r.status = 'open')::text, '<null>');
insert into public._fixture (k, v)
select 'tr1_actioned', coalesce((select count(*) from public.reports r where r.track_id = '16c00001-0000-0000-0000-000000000001' and r.status = 'actioned' and r.closed_by = '16a00005-0000-0000-0000-000000000005')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('td_again', $sql$
  select 1 from public.take_down_track('16c00001-0000-0000-0000-000000000001')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('l_tr1', $sql$
  select 1 from public.tracks t where t.id = '16c00001-0000-0000-0000-000000000001'
$sql$);
select public._probe('l_play_taken_down', $sql$
  select public.record_play('16c00001-0000-0000-0000-000000000001')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('t_tr1_status', $sql$
  select t.status from public.tracks t where t.id = '16c00001-0000-0000-0000-000000000001'
$sql$);
select public._probe('t_remove_taken_down', $sql$
  select public.remove_my_track('16c00001-0000-0000-0000-000000000001')
$sql$);
select public._probe('t_edit_taken_down', $sql$
  update public.tracks set title = 'T16 Hacked' where id = '16c00001-0000-0000-0000-000000000001'
$sql$);
reset role;
insert into public._fixture (k, v)
select 'tr1_title_after', coalesce((select t.title from public.tracks t where t.id = '16c00001-0000-0000-0000-000000000001')::text, '<null>');

-- -- 7. take_down_photo(), and a frozen slot
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('tp_non_manager', $sql$
  select 1 from public.take_down_photo('16f00002-0000-0000-0000-000000000002')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('tp_hidden', $sql$
  select 1 from public.take_down_photo('16f00003-0000-0000-0000-000000000003')
$sql$);
select public._probe('tp_invented', $sql$
  select 1 from public.take_down_photo('16ffffff-0000-0000-0000-0000000000ff')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('tp_own_photo', $sql$
  select 1 from public.take_down_photo('16f00006-0000-0000-0000-000000000006')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('tp_ok_matches', $sql$
  select d.owner_email || '|' || d.item_label from public.take_down_photo('16f00002-0000-0000-0000-000000000002') d
$sql$);
select public._probe_value('tp_ok_everyone', $sql$
  select d.owner_email || '|' || d.item_label from public.take_down_photo('16f00001-0000-0000-0000-000000000001') d
$sql$);
reset role;
insert into public._fixture (k, v)
select 'p2_visibility', coalesce((select pp.visibility from public.profile_photos pp where pp.id = '16f00002-0000-0000-0000-000000000002')::text, '<null>');
insert into public._fixture (k, v)
select 'p2_takedown', coalesce((select count(*) from public.takedowns td where td.photo_id = '16f00002-0000-0000-0000-000000000002' and td.reversed_at is null and td.previous_value = 'matches' and td.snapshot_path = (select pp.path from public.profile_photos pp where pp.id = '16f00002-0000-0000-0000-000000000002'))::text, '<null>');
insert into public._fixture (k, v)
select 'b_reports_still_open', coalesce((select count(*) from public.reports r where r.subject_id = '16a00002-0000-0000-0000-000000000002' and r.item_type = 'person' and r.status = 'open')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('m_photos_taken_down', $sql$
  select 1 from public.report_person_photos('16a00002-0000-0000-0000-000000000002') p where p.visibility = 'taken_down' and p.path is null
$sql$);
select public._probe_count('m_photos_total', $sql$
  select 1 from public.report_person_photos('16a00002-0000-0000-0000-000000000002')
$sql$);
select public._probe_value('m_taken_down_photo_view', $sql$
  select public.can_view_photo('16a00002-0000-0000-0000-000000000002/16f00002-0000-0000-0000-000000000002.webp')::text
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('l_photo1', $sql$
  select public.can_view_photo('16a00002-0000-0000-0000-000000000002/16f00001-0000-0000-0000-000000000001.webp')::text
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00002-0000-0000-0000-000000000002","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('b_photo1_owner', $sql$
  select public.can_view_photo('16a00002-0000-0000-0000-000000000002/16f00001-0000-0000-0000-000000000001.webp')::text
$sql$);
select public._probe('b_vis_on_frozen', $sql$
  select public.set_photo_visibility(2, 'everyone')
$sql$);
select public._probe('b_vis_on_frozen_everyone_slot', $sql$
  select public.set_photo_visibility(1, 'hidden')
$sql$);
select public._probe('b_clear_frozen', $sql$
  select public.clear_photo_slot(2)
$sql$);
select public._probe('b_replace_frozen', $sql$
  select public.set_photo_slot(2, '16f00099-0000-0000-0000-000000000099'::uuid)
$sql$);
select public._probe('b_set_taken_down', $sql$
  select public.set_photo_visibility(4, 'taken_down')
$sql$);
select public._probe('b_vis_control', $sql$
  select public.set_photo_visibility(4, 'matches')
$sql$);
select public._probe_value('b_my_photo_visibility', $sql$
  select p.visibility from public.my_photos() p where p.slot = 2
$sql$);

-- -- 8. close_reports(), and the closed side of the queue
set local request.jwt.claims =
  '{"sub":"16a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('close_non_manager', $sql$
  select public.close_reports('person', '16a00002-0000-0000-0000-000000000002')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('close_bad_outcome', $sql$
  select public.close_reports('person', '16a00002-0000-0000-0000-000000000002', 'banana')
$sql$);
select public._probe('close_bad_type', $sql$
  select public.close_reports('nonsense', '16a00002-0000-0000-0000-000000000002')
$sql$);
select public._probe('close_nothing_open', $sql$
  select public.close_reports('person', '16a00008-0000-0000-0000-000000000008')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('close_about_me', $sql$
  select public.close_reports('person', '16a00006-0000-0000-0000-000000000006')
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('close_b', $sql$
  select public.close_reports('person', '16a00002-0000-0000-0000-000000000002', 'actioned')::text
$sql$);
select public._probe('close_b_again', $sql$
  select public.close_reports('person', '16a00002-0000-0000-0000-000000000002', 'actioned')
$sql$);
select public._probe_value('close_t2track', $sql$
  select public.close_reports('track', '16c00031-0000-0000-0000-000000000031')::text
$sql$);
reset role;
insert into public._fixture (k, v)
select 't2_report_status', coalesce((select r.status from public.reports r where r.id = (select f.v from public._fixture f where f.k = 'rep_l_t2')::uuid)::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('q_open_b_after', $sql$
  select 1 from public.admin_reports_queue('open') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_count('q_closed_b', $sql$
  select 1 from public.admin_reports_queue('closed') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_closed_b_outcome', $sql$
  select q.outcome from public.admin_reports_queue('closed') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_closed_b_when', $sql$
  select (q.closed_at is not null)::text from public.admin_reports_queue('closed') q where q.label = 'T16 Bravo'
$sql$);
select public._probe_value('q_closed_tr1_takedown', $sql$
  select (q.takedown_id is not null)::text from public.admin_reports_queue('closed') q where q.label = 'T16 Track 1'
$sql$);
select public._probe_value('m_matches_photo_closed', $sql$
  select public.can_view_photo('16a00002-0000-0000-0000-000000000002/16f00007-0000-0000-0000-000000000007.webp')::text
$sql$);
select public._probe_count('m_t2_track_closed', $sql$
  select 1 from public.tracks t where t.id = '16c00031-0000-0000-0000-000000000031'
$sql$);

-- -- 9. reverse_takedown(), admin_takedowns(): admins only
reset role;
insert into public._fixture (k, v)
select 'td_tr1', coalesce((select td.id from public.takedowns td where td.track_id = '16c00001-0000-0000-0000-000000000001' and td.reversed_at is null)::text, '<null>');
insert into public._fixture (k, v)
select 'td_p2', coalesce((select td.id from public.takedowns td where td.photo_id = '16f00002-0000-0000-0000-000000000002' and td.reversed_at is null)::text, '<null>');
insert into public._fixture (k, v)
select 'td_p1', coalesce((select td.id from public.takedowns td where td.photo_id = '16f00001-0000-0000-0000-000000000001' and td.reversed_at is null)::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rev_non_admin', $sql$
  select 1 from public.reverse_takedown((select f.v from public._fixture f where f.k = 'td_tr1')::uuid)
$sql$);
select public._probe('td_list_non_admin', $sql$
  select 1 from public.admin_takedowns()
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('ad_list_track', $sql$
  select 1 from public.admin_takedowns() d where d.item_label = 'T16 Track 1'
$sql$);
select public._probe_count('ad_list_photos', $sql$
  select 1 from public.admin_takedowns() d where d.owner_name = 'T16 Bravo' and d.item_type = 'photo'
$sql$);
select public._probe_value('rev_track', $sql$
  select d.owner_email || '|' || d.item_label from public.reverse_takedown((select f.v from public._fixture f where f.k = 'td_tr1')::uuid) d
$sql$);
reset role;
insert into public._fixture (k, v)
select 'tr1_after_reverse', coalesce((select t.status from public.tracks t where t.id = '16c00001-0000-0000-0000-000000000001')::text, '<null>');
insert into public._fixture (k, v)
select 'td_reversed', coalesce((select (td.reversed_at is not null and td.reversed_by = '16a00007-0000-0000-0000-000000000007') from public.takedowns td where td.id = (select f.v from public._fixture f where f.k = 'td_tr1')::uuid)::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rev_again', $sql$
  select 1 from public.reverse_takedown((select f.v from public._fixture f where f.k = 'td_tr1')::uuid)
$sql$);
select public._probe('rev_invented', $sql$
  select 1 from public.reverse_takedown('16dfffff-0000-0000-0000-0000000000ff')
$sql$);
select public._probe_value('rev_photo2', $sql$
  select d.item_label from public.reverse_takedown((select f.v from public._fixture f where f.k = 'td_p2')::uuid) d
$sql$);
select public._probe_value('rev_photo1', $sql$
  select d.item_label from public.reverse_takedown((select f.v from public._fixture f where f.k = 'td_p1')::uuid) d
$sql$);
reset role;
insert into public._fixture (k, v)
select 'p2_after_reverse', coalesce((select pp.visibility from public.profile_photos pp where pp.id = '16f00002-0000-0000-0000-000000000002')::text, '<null>');
insert into public._fixture (k, v)
select 'p1_after_reverse', coalesce((select pp.visibility from public.profile_photos pp where pp.id = '16f00001-0000-0000-0000-000000000001')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"16a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('ad_list_after', $sql$
  select 1 from public.admin_takedowns() d where d.item_label = 'T16 Track 1' or d.owner_name = 'T16 Bravo'
$sql$);
set local request.jwt.claims =
  '{"sub":"16a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('l_tr1_after', $sql$
  select 1 from public.tracks t where t.id = '16c00001-0000-0000-0000-000000000001'
$sql$);
select public._probe_value('l_photo1_after', $sql$
  select public.can_view_photo('16a00002-0000-0000-0000-000000000002/16f00001-0000-0000-0000-000000000001.webp')::text
$sql$);

-- -- 10. The closed lists and the report constraints, as the owner
reset role;
select public._probe('ck_track_status', $sql$
  update public.tracks set status = 'banana' where id = '16c00003-0000-0000-0000-000000000003'
$sql$);
select public._probe('ck_track_taken_down', $sql$
  update public.tracks set status = 'taken_down' where id = '16c00003-0000-0000-0000-000000000003'
$sql$);
select public._probe('ck_photo_visibility', $sql$
  update public.profile_photos set visibility = 'banana' where id = '16f00005-0000-0000-0000-000000000005'
$sql$);
select public._probe('ck_photo_taken_down', $sql$
  update public.profile_photos set visibility = 'taken_down' where id = '16f00005-0000-0000-0000-000000000005'
$sql$);
select public._probe('ck_report_reason', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, reason) values ('16a00003-0000-0000-0000-000000000003', 'person', '16a00008-0000-0000-0000-000000000008', 'nonsense')
$sql$);
select public._probe('ck_report_track_reason_on_person', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, reason) values ('16a00003-0000-0000-0000-000000000003', 'person', '16a00008-0000-0000-0000-000000000008', 'hateful')
$sql$);
select public._probe('ck_report_track_shape', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, reason) values ('16a00003-0000-0000-0000-000000000003', 'track', '16a00004-0000-0000-0000-000000000004', 'spam')
$sql$);
select public._probe('ck_report_person_with_track', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, track_id, reason) values ('16a00003-0000-0000-0000-000000000003', 'person', '16a00004-0000-0000-0000-000000000004', '16c00002-0000-0000-0000-000000000002', 'spam_scam')
$sql$);
select public._probe('ck_report_other_no_text', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, reason) values ('16a00003-0000-0000-0000-000000000003', 'person', '16a00008-0000-0000-0000-000000000008', 'other')
$sql$);
select public._probe('ck_report_long_text', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, reason, details) values ('16a00003-0000-0000-0000-000000000003', 'person', '16a00008-0000-0000-0000-000000000008', 'spam_scam', 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx')
$sql$);
select public._probe('ck_report_self', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, reason) values ('16a00008-0000-0000-0000-000000000008', 'person', '16a00008-0000-0000-0000-000000000008', 'spam_scam')
$sql$);
select public._probe('ck_report_open_with_closed_at', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, reason, closed_at) values ('16a00003-0000-0000-0000-000000000003', 'person', '16a00008-0000-0000-0000-000000000008', 'spam_scam', now())
$sql$);
select public._probe('ck_report_duplicate_open', $sql$
  insert into public.reports (reporter_id, item_type, subject_id, reason) values ('16a00001-0000-0000-0000-000000000001', 'person', '16a00006-0000-0000-0000-000000000006', 'spam_scam')
$sql$);
select public._probe('ck_takedown_first', $sql$
  insert into public.takedowns (item_type, track_id, owner_id, snapshot_path, previous_value) values ('track', '16c00002-0000-0000-0000-000000000002', '16a00004-0000-0000-0000-000000000004', 'p', 'published')
$sql$);
select public._probe('ck_takedown_second_active', $sql$
  insert into public.takedowns (item_type, track_id, owner_id, snapshot_path, previous_value) values ('track', '16c00002-0000-0000-0000-000000000002', '16a00004-0000-0000-0000-000000000004', 'p', 'published')
$sql$);
select public._probe('ck_takedown_shape', $sql$
  insert into public.takedowns (item_type, owner_id, snapshot_path, previous_value) values ('track', '16a00004-0000-0000-0000-000000000004', 'p', 'published')
$sql$);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_pre_t2_track'),
  '0',
  'before any report, a manager who blocked an artist does not see their track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_pre_t2_track'),
  '0',
  'and nor does a member the artist blocked'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_non_member'),
  'P0031',
  'a signed-in non-member cannot report'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_bad_source'),
  '22023',
  'an unknown source is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_track_reason_on_person'),
  '22023',
  'a track reason is refused on a person'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_person_reason_on_track'),
  '22023',
  'a person reason is refused on a track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_unknown_reason'),
  '22023',
  'an unknown reason is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_other_no_text'),
  'P0055',
  'something else with no text is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_other_blank_text'),
  'P0055',
  'and with only blank text'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_text_too_long'),
  '22023',
  'text over 500 characters is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_invented_offer'),
  'P0053',
  'an invented offer is not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_other_viewers_offer'),
  'P0053',
  'somebody else''s offer is not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_offer_id_as_connection'),
  'P0053',
  'an offer id is not a connection'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_removed_track'),
  'P0053',
  'a track that is not published is not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_self_artist_page'),
  'P0054',
  'an artist cannot report their own page'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_self_track'),
  'P0054',
  'or their own track'
);

insert into _tap (line)
select is(
  (((select f.v ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._fixture f where f.k = 'rep_a_b')))::text,
  'true',
  'a report from an offer returns a report id'
);

insert into _tap (line)
select is(
  (((select r.outcome = f.v from public._role_probe r, public._fixture f where r.case_name = 'fr_repeat' and f.k = 'rep_a_b')))::text,
  'true',
  'reporting the same person again returns the first report'
);

insert into _tap (line)
select is(
  (((select r.outcome = f.v from public._role_probe r, public._fixture f where r.case_name = 'fr_via_connection' and f.k = 'rep_a_b')))::text,
  'true',
  'the same person through a different handle is the same item'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'a_b_open'),
  '1',
  'and there is one open report, not three'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'a_b_reason'),
  'harassment',
  'the first report''s reason stands'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'a_b_details'),
  'keeps messaging me',
  'its text is trimmed'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'a_b_stored'),
  'true',
  'reporter, subject, kind and state are stored'
);

insert into _tap (line)
select is(
  (((select f.v ~ '^[0-9a-f]{8}-' from public._fixture f where f.k = 'rep_c_b')))::text,
  'true',
  'a second reporter''s report is its own'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'fr_c_track1')))::text,
  'true',
  'a track report with text lands'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'fr_a_track1')))::text,
  'true',
  'a track report without text lands'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'fr_a_mgr_track')))::text,
  'true',
  'a report on a manager''s track lands'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'fr_a_m2')))::text,
  'true',
  'a report on a manager''s artist page lands'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'fr_l_artist')))::text,
  'true',
  'a report on an artist page lands'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'fr_l_other_text')))::text,
  'true',
  'something else with text lands'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'fr_l_t2track')))::text,
  'true',
  'a report on a track lands'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'fr_block_person')))::text,
  'true',
  'a person report with also_block lands'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'fr_block_track')))::text,
  'true',
  'a track report with also_block lands'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'l_blocks_t_before'),
  '0',
  'a report without also_block creates no block'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'a_t3_blocks'),
  '1',
  'also_block blocks the person in the same call'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'a_t3_reports'),
  '1',
  'and the report is filed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'fr_hidden_after_block'),
  'P0053',
  'a blocked person can no longer be reported'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'c_t3_blocks'),
  '1',
  'reporting a track with also_block blocks its artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c_select_reports'),
  '42501',
  'a member cannot read reports'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c_select_takedowns'),
  '42501',
  'or takedowns'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c_select_suspensions'),
  '42501',
  'or suspensions'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_file_report'),
  '42501',
  'anon cannot call file_report'
);

insert into _tap (line)
select is(
  (((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and exists (select 1 from unnest(coalesce(p.proargnames, '{}'::text[])) a where a ~* 'reporter'))))::text,
  '0',
  'no public function takes or returns a reporter'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_non_manager'),
  'P0026',
  'a member cannot read the queue'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_bad_view'),
  '22023',
  'an unknown view is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_b_rows'),
  '1',
  'a person with two reports is one row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_b_count'),
  '2',
  'with a count of two'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_b_reasons'),
  '2',
  'and both reasons'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_b_details'),
  'keeps messaging me',
  'carrying the words written'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_b_details_n'),
  '1',
  'and only the words that were written'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_b_type'),
  'person',
  'a person group is a person'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_b_about_me'),
  'false',
  'a report about somebody else is not about the manager'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_b_outcome'),
  '<null>',
  'an open group has no outcome'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_tr1_count'),
  '2',
  'a track with two reports is one row with a count of two'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_tr1_owner'),
  'T16 Act',
  'naming the artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_tr1_status'),
  'published',
  'and the track''s status'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_tr1_type'),
  'track',
  'a track group is a track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_closed_b_before'),
  '0',
  'nothing is closed yet'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_m2_about_me'),
  'true',
  'a report about the manager themselves is marked about_me'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_post_t2_track'),
  '1',
  'through an open report a manager sees a track they could not before'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_matches_photo'),
  'true',
  'and a Matches-only photo of the reported person'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_hidden_photo'),
  'false',
  'never a Hidden one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_person_photos'),
  '4',
  'the reported person''s Everyone and Matches-only photos are listed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_person_photos_hidden'),
  '0',
  'and no Hidden one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_photos_no_report'),
  'P0056',
  'a person with no open report cannot be browsed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm2_photos_about_self'),
  'P0057',
  'a manager cannot review a report about themselves'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_post_t2_track'),
  '0',
  'a member does not gain the track because it was reported'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_matches_photo'),
  'false',
  'or the photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_photos_non_manager'),
  'P0026',
  'a member cannot list a person''s photos'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'td_non_manager'),
  'P0026',
  'a member cannot take down a track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'td_no_open_report'),
  'P0056',
  'a manager cannot take down a track with no open report'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'td_invented'),
  'P0056',
  'or one that does not exist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'td_removed_track'),
  'P0058',
  'a track that is not published cannot be taken down'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'td_own_track'),
  'P0057',
  'a manager cannot take down their own track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'td_ok'),
  't16.4@example.edu|T16 Track 1',
  'a takedown returns the owner''s address and the track, never a reporter'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'tr1_status'),
  'taken_down',
  'the track is taken_down'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'tr1_takedown'),
  '1',
  'one takedown records the previous status, the snapshot and who'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'tr1_open_reports'),
  '0',
  'no open report is left on it'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'tr1_actioned'),
  '2',
  'both reports are actioned by the manager'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'td_again'),
  'P0056',
  'taking it down again has nothing open to act on'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_tr1'),
  '0',
  'a listener cannot see a taken-down track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_play_taken_down'),
  'P0009',
  'or play it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 't_tr1_status'),
  'taken_down',
  'its owner can see it, and its status'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 't_remove_taken_down'),
  'P0008',
  'the owner cannot remove it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 't_edit_taken_down'),
  'ok',
  'an edit of a taken-down track runs and changes nothing'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'tr1_title_after'),
  'T16 Track 1',
  'its title is unchanged'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tp_non_manager'),
  'P0026',
  'a member cannot take down a photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tp_hidden'),
  'P0059',
  'a Hidden photo cannot be taken down'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tp_invented'),
  'P0056',
  'nor one that does not exist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tp_own_photo'),
  'P0057',
  'a manager cannot take down their own photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tp_ok_matches'),
  't16.2@example.edu|photo 2',
  'a Matches-only photo is taken down, and the owner is named'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tp_ok_everyone'),
  't16.2@example.edu|photo 1',
  'an Everyone photo too'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'p2_visibility'),
  'taken_down',
  'its visibility is taken_down'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'p2_takedown'),
  '1',
  'with the previous visibility and the path recorded'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'b_reports_still_open'),
  '2',
  'taking down a photo leaves the person''s reports open'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_photos_taken_down'),
  '2',
  'a manager still sees the two taken-down photos, with no path'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_photos_total'),
  '4',
  'alongside the two still up'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_taken_down_photo_view'),
  'false',
  'a manager cannot view a taken-down photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_photo1'),
  'false',
  'nobody else can view a taken-down photo that was Everyone'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_photo1_owner'),
  'true',
  'its owner still can'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_vis_on_frozen'),
  'P0065',
  'the owner cannot change who sees a taken-down photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_vis_on_frozen_everyone_slot'),
  'P0065',
  'in either slot'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_clear_frozen'),
  'P0065',
  'or clear the slot'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_replace_frozen'),
  'P0065',
  'or replace it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_set_taken_down'),
  'P0036',
  'taken_down is not a value anybody can set'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_vis_control'),
  'ok',
  'an ordinary slot still changes'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_my_photo_visibility'),
  'taken_down',
  'the owner''s own list says taken_down'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'close_non_manager'),
  'P0026',
  'a member cannot close reports'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'close_bad_outcome'),
  '22023',
  'an unknown outcome is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'close_bad_type'),
  '22023',
  'and an unknown item type'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'close_nothing_open'),
  'P0056',
  'a person with nothing open cannot be closed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'close_about_me'),
  'P0057',
  'a manager cannot close a report about themselves'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'close_b'),
  '2',
  'closing a person closes both reports'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'close_b_again'),
  'P0056',
  'and then nothing is open'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'close_t2track'),
  '1',
  'dismissing a track closes its report'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 't2_report_status'),
  'dismissed',
  'as dismissed by default'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_open_b_after'),
  '0',
  'a closed person leaves the open queue'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_closed_b'),
  '1',
  'and is in the closed one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_closed_b_outcome'),
  'actioned',
  'with its outcome'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_closed_b_when'),
  'true',
  'and when it closed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_closed_tr1_takedown'),
  'true',
  'a taken-down track in the closed queue carries its takedown'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_matches_photo_closed'),
  'false',
  'once the reports are closed the manager no longer sees the person''s photos'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_t2_track_closed'),
  '0',
  'or the track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rev_non_admin'),
  'P0027',
  'a manager cannot reverse a takedown'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'td_list_non_admin'),
  'P0027',
  'or list them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ad_list_track'),
  '1',
  'an admin lists the track takedown'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ad_list_photos'),
  '2',
  'and both photo takedowns'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rev_track'),
  't16.4@example.edu|T16 Track 1',
  'reversing returns the owner and the item'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'tr1_after_reverse'),
  'published',
  'the track is published again'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'td_reversed'),
  'true',
  'the takedown records who reversed it, and when'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rev_again'),
  'P0060',
  'a reversed takedown cannot be reversed again'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rev_invented'),
  'P0060',
  'nor one that does not exist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rev_photo2'),
  'photo 2',
  'a photo takedown reverses'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rev_photo1'),
  'photo 1',
  'both of them'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'p2_after_reverse'),
  'matches',
  'a photo returns to its previous visibility'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'p1_after_reverse'),
  'everyone',
  'whichever it was'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ad_list_after'),
  '0',
  'nothing reversed is still listed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_tr1_after'),
  '1',
  'a listener sees the restored track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_photo1_after'),
  'true',
  'and the restored photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_track_status'),
  '23514',
  'tracks.status refuses an unknown value'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_track_taken_down'),
  'ok',
  'and accepts taken_down'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_photo_visibility'),
  '23514',
  'profile_photos.visibility refuses an unknown value'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_photo_taken_down'),
  'ok',
  'and accepts taken_down'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_report_reason'),
  '23514',
  'an unknown person reason is a check violation'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_report_track_reason_on_person'),
  '23514',
  'a track reason on a person is too'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_report_track_shape'),
  '23514',
  'a track report needs a track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_report_person_with_track'),
  '23514',
  'a person report cannot carry one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_report_other_no_text'),
  '23514',
  'something else needs text in the table too'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_report_long_text'),
  '23514',
  'text over 500 characters is refused in the table'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_report_self'),
  '23514',
  'a report about oneself is refused in the table'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_report_open_with_closed_at'),
  '23514',
  'an open report cannot have a closing time'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_report_duplicate_open'),
  '23505',
  'a second open report on the same item by the same reporter is refused in the table'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_takedown_first'),
  'ok',
  'a takedown row inserts'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_takedown_second_active'),
  '23505',
  'a second active takedown on the same item is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_takedown_shape'),
  '23514',
  'a track takedown needs a track'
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
