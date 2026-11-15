-- pgTAP: suspension (0030).
--
-- RUN THIS AFTER 0030. Against a database without it every assertion fails
-- (42883 no such function, 42703 no such column).
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: the fixture members, artists, tracks, photos, reports,
-- suspensions and offers, the referral links the 0016 triggers create, the
-- changes to app_settings, the probe tables and the temp table. Nothing is kept.
-- That RAISE is also how the results reach you: the SQL Editor shows only the
-- last statement's result, so every assertion appends a line to a temp table and
-- the exception message carries the whole transcript.
--
-- Any line starting "not ok" is a failure, and the line after it says which.
--
-- MUST run inside a transaction. This file writes auth.users, profiles,
-- artists, tracks, photos, reports, suspensions AND app_settings (the member
-- cap, to prove a suspended member still holds a seat), and uses SET LOCAL
-- ROLE. Outside a transaction the app_settings change would stay.
--
-- HOW IT IS BUILT. The same shape as tests 15 and 16: probes run as a named
-- role and record an outcome; assertions read them back at the end as the owner;
-- anything only the owner can read is captured into public._fixture at the
-- moment it is true.
--
-- WHAT A STACK IS COMPARED TO. my_matches() reads the whole database, so every
-- stack assertion counts ONE named T17 fixture and never the stack's size. The
-- one thing that cannot be protected against is a dev database with more than 50
-- members who outrank the fixtures on score (docs/STATUS.md, test 13).
--
-- What this file does NOT test, and why
--
--   * The last-admin refusal (P0044) in suspend_member(). It fires only for an
--     admin who is the ONLY active admin, and a database with your real admin in
--     it never has one. The same limit applies to set_admin() in test 12, which
--     explains it and gives the manual run for it. For suspend_member(), in a
--     scratch transaction:
--
--       begin;
--         update public.profiles set is_admin = false
--          where is_admin and id <> '<an admin id>';
--         -- file a person report about '<that admin id>' first, then, as a manager:
--         select public.suspend_member('<that admin id>');   -- expect P0044
--       rollback;
--
--     The refusal an admin DOES meet in practice, "demote first" (P0063), is
--     asserted here for an admin who is not the last.
--   * A cached match_offers.reason that already names a suspended artist. It is
--     shown until that offer expires (at most 24 hours); the stored string cannot
--     be recomputed on read. match_detail() is filtered at once and is asserted.
--   * The proxy gate and the /suspended page. They are app code.
--   * Ambient music. The ambient queue filters through the same helper the other
--     readers do, which test 15 exercises for blocks; the record functions that
--     refuse a hidden artist's track are asserted here.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(109);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   S      a member who is suspended mid-test, then lifted, then suspended again
--   SA     an artist suspended and lifted the same way, with two tracks
--   M, AD  a manager and an admin, who act
--   MG, AG a manager and an admin who are REPORTED, to prove neither can be
--          suspended before being demoted
--   L      a listener who follows SA and saved one of its tracks
--   U, V   two members who both follow SA: U's stack holds V, S and SA
--   K      a member with a mutual connection to S
--   R      the reporter
--   SM, SD a manager and an admin who are ALREADY suspended
--   NM     signed in, NO profile
-- ---------------------------------------------------------------------------
delete from public.referral_links
 where owner_id in (
   '17a00001-0000-0000-0000-000000000001',
   '17a00002-0000-0000-0000-000000000002',
   '17a00003-0000-0000-0000-000000000003',
   '17a00004-0000-0000-0000-000000000004',
   '17a00005-0000-0000-0000-000000000005',
   '17a00006-0000-0000-0000-000000000006',
   '17a00007-0000-0000-0000-000000000007',
   '17a00008-0000-0000-0000-000000000008',
   '17a00009-0000-0000-0000-000000000009',
   '17a0000a-0000-0000-0000-00000000000a',
   '17a0000b-0000-0000-0000-00000000000b',
   '17a0000c-0000-0000-0000-00000000000c',
   '17a0000d-0000-0000-0000-00000000000d'
 );

delete from public.artists
 where id in (
   '17a00002-0000-0000-0000-000000000002'
 );

delete from auth.users
 where id in (
   '17a00001-0000-0000-0000-000000000001',
   '17a00002-0000-0000-0000-000000000002',
   '17a00003-0000-0000-0000-000000000003',
   '17a00004-0000-0000-0000-000000000004',
   '17a00005-0000-0000-0000-000000000005',
   '17a00006-0000-0000-0000-000000000006',
   '17a00007-0000-0000-0000-000000000007',
   '17a00008-0000-0000-0000-000000000008',
   '17a00009-0000-0000-0000-000000000009',
   '17a0000a-0000-0000-0000-00000000000a',
   '17a0000b-0000-0000-0000-00000000000b',
   '17a0000c-0000-0000-0000-00000000000c',
   '17a0000d-0000-0000-0000-00000000000d',
   '17b0000f-0000-0000-0000-00000000000f'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '17a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't17.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't17.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't17.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't17.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't17.5@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a00006-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 't17.6@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a00007-0000-0000-0000-000000000007', 'authenticated', 'authenticated', 't17.7@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a00008-0000-0000-0000-000000000008', 'authenticated', 'authenticated', 't17.8@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a00009-0000-0000-0000-000000000009', 'authenticated', 'authenticated', 't17.9@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a0000a-0000-0000-0000-00000000000a', 'authenticated', 'authenticated', 't17.10@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a0000b-0000-0000-0000-00000000000b', 'authenticated', 'authenticated', 't17.11@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a0000c-0000-0000-0000-00000000000c', 'authenticated', 'authenticated', 't17.12@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17a0000d-0000-0000-0000-00000000000d', 'authenticated', 'authenticated', 't17.13@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '17b0000f-0000-0000-0000-00000000000f', 'authenticated', 'authenticated', 't17.99@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, is_admin, suspended_at)
values
  ('17a00001-0000-0000-0000-000000000001', 'T17 Suspect', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('17a00002-0000-0000-0000-000000000002', 'T17 Suspect Artist', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('17a00003-0000-0000-0000-000000000003', 'T17 Manager', true, array[]::text[], '{}'::text[], true, false, null),
  ('17a00004-0000-0000-0000-000000000004', 'T17 Admin', true, array[]::text[], '{}'::text[], false, true, null),
  ('17a00005-0000-0000-0000-000000000005', 'T17 Managed', true, array[]::text[], '{}'::text[], true, false, null),
  ('17a00006-0000-0000-0000-000000000006', 'T17 Admined', true, array[]::text[], '{}'::text[], false, true, null),
  ('17a00007-0000-0000-0000-000000000007', 'T17 Listener', true, array[]::text[], '{}'::text[], false, false, null),
  ('17a00008-0000-0000-0000-000000000008', 'T17 You', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('17a00009-0000-0000-0000-000000000009', 'T17 Vee', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('17a0000a-0000-0000-0000-00000000000a', 'T17 Reporter', true, array[]::text[], '{}'::text[], false, false, null),
  ('17a0000b-0000-0000-0000-00000000000b', 'T17 Suspended Mgr', true, array[]::text[], '{}'::text[], true, false, now()),
  ('17a0000c-0000-0000-0000-00000000000c', 'T17 Suspended Admin', true, array[]::text[], '{}'::text[], false, true, now()),
  ('17a0000d-0000-0000-0000-00000000000d', 'T17 Keeper', true, array[]::text[], '{}'::text[], false, false, null);

insert into public.artists (id, artist_name)
values ('17a00002-0000-0000-0000-000000000002', 'T17 Suspect Act');

insert into public.tracks
  (id, artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status)
select
  v.id::uuid, '17a00002-0000-0000-0000-000000000002'::uuid, v.title, 'Gospel',
  '17a00002-0000-0000-0000-000000000002' || '/' || gen_random_uuid()::text || '.mp3',
  1024, now(), 'published'
from (values
  ('17c00001-0000-0000-0000-000000000001', 'T17 Track 1'),
  ('17c00002-0000-0000-0000-000000000002', 'T17 Track 2')
) as v (id, title);

-- A photo set to everyone for everybody who browses or is browsed: a stack needs
-- one to be built and to be in. profile_photos has no client grants, so the ids
-- are explicit because `path` is GENERATED from user_id and id.
insert into public.profile_photos (id, user_id, position, visibility)
values
  ('17f00001-0000-0000-0000-000000000001', '17a00001-0000-0000-0000-000000000001', 1, 'everyone'),
  ('17f00002-0000-0000-0000-000000000002', '17a00002-0000-0000-0000-000000000002', 1, 'everyone'),
  ('17f00003-0000-0000-0000-000000000003', '17a00008-0000-0000-0000-000000000008', 1, 'everyone'),
  ('17f00004-0000-0000-0000-000000000004', '17a00009-0000-0000-0000-000000000009', 1, 'everyone');

-- L and U and V follow SA, and L saved SA's first track.
insert into public.artist_follows (user_id, artist_id)
values ('17a00007-0000-0000-0000-000000000007', '17a00002-0000-0000-0000-000000000002'), ('17a00008-0000-0000-0000-000000000008', '17a00002-0000-0000-0000-000000000002'), ('17a00009-0000-0000-0000-000000000009', '17a00002-0000-0000-0000-000000000002');

insert into public.saved_tracks (user_id, track_id)
values ('17a00007-0000-0000-0000-000000000007', '17c00001-0000-0000-0000-000000000001');

-- K and S said hi to each other: a mutual connection that suspension must hide.
-- K, not U: a stack never offers somebody the viewer has already decided on, and
-- U's stack is what has to hold S.
insert into public.match_decisions (id, viewer_id, candidate_id, decision)
values ('17d00001-0000-0000-0000-000000000001', '17a0000d-0000-0000-0000-00000000000d', '17a00001-0000-0000-0000-000000000001', 'hi'), ('17d00002-0000-0000-0000-000000000002', '17a00001-0000-0000-0000-000000000001', '17a0000d-0000-0000-0000-00000000000d', 'hi');

-- R's offers, for the people R reports through an offer.
insert into public.match_offers (id, viewer_id, candidate_id, rank, score, reason)
values
  ('17e00001-0000-0000-0000-000000000001', '17a0000a-0000-0000-0000-00000000000a', '17a00001-0000-0000-0000-000000000001', 1, 1, 'T17 reason'),
  ('17e00002-0000-0000-0000-000000000002', '17a0000a-0000-0000-0000-00000000000a', '17a00005-0000-0000-0000-000000000005', 2, 1, 'T17 reason'),
  ('17e00003-0000-0000-0000-000000000003', '17a0000a-0000-0000-0000-00000000000a', '17a00006-0000-0000-0000-000000000006', 3, 1, 'T17 reason');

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


-- -- 0. Before any suspension: stacks built, everything visible
set local request.jwt.claims =
  '{"sub":"17a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('u_pre_has_s', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T17 Suspect'
$sql$);
select public._probe_count('u_pre_has_sa', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T17 Suspect Artist'
$sql$);
select public._probe_value('u_pre_v_reason', $sql$
  select m.reason from public.my_matches() m where m.display_name = 'T17 Vee'
$sql$);
reset role;
insert into public._fixture (k, v)
select 'u_offer_s', coalesce((select mo.id from public.match_offers mo where mo.viewer_id = '17a00008-0000-0000-0000-000000000008' and mo.candidate_id = '17a00001-0000-0000-0000-000000000001')::text, '<null>');
insert into public._fixture (k, v)
select 'u_offer_v', coalesce((select mo.id from public.match_offers mo where mo.viewer_id = '17a00008-0000-0000-0000-000000000008' and mo.candidate_id = '17a00009-0000-0000-0000-000000000009')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"17a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('u_pre_detail_artists', $sql$
  select jsonb_array_length(d.shared_artists)::text from public.match_detail((select f.v from public._fixture f where f.k = 'u_offer_v')::uuid) d
$sql$);
set local request.jwt.claims =
  '{"sub":"17a0000d-0000-0000-0000-00000000000d","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('k_pre_conn_s', $sql$
  select 1 from public.my_connections() c where c.display_name = 'T17 Suspect'
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('l_pre_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '17a00002-0000-0000-0000-000000000002'
$sql$);
select public._probe_count('l_pre_artist', $sql$
  select 1 from public.artists a where a.id = '17a00002-0000-0000-0000-000000000002'
$sql$);
select public._probe_value('l_pre_slug', $sql$
  select (public.artist_share_slug('17a00002-0000-0000-0000-000000000002') is not null)::text
$sql$);
select public._probe_value('l_pre_photo', $sql$
  select public.can_view_photo('17a00002-0000-0000-0000-000000000002/17f00002-0000-0000-0000-000000000002.webp')::text
$sql$);
select public._probe_count('l_pre_saved', $sql$
  select 1 from public.saved_tracks st where st.track_id = '17c00001-0000-0000-0000-000000000001'
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00002-0000-0000-0000-000000000002","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('sa_pre_is_artist', $sql$
  select public.is_artist()::text
$sql$);

-- -- 1. R files the person reports the managers act on
set local request.jwt.claims =
  '{"sub":"17a0000a-0000-0000-0000-00000000000a","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('r_rep_s', $sql$
  select public.file_report('offer', '17e00001-0000-0000-0000-000000000001'::uuid, 'harassment', null, false)::text
$sql$);
select public._probe_value('r_rep_sa', $sql$
  select public.file_report('artist', '17a00002-0000-0000-0000-000000000002'::uuid, 'harassment', null, false)::text
$sql$);
select public._probe_value('r_rep_mg', $sql$
  select public.file_report('offer', '17e00002-0000-0000-0000-000000000002'::uuid, 'harassment', null, false)::text
$sql$);
select public._probe_value('r_rep_ag', $sql$
  select public.file_report('offer', '17e00003-0000-0000-0000-000000000003'::uuid, 'harassment', null, false)::text
$sql$);

-- -- 2. suspend_member(): the refusals, in the order they are checked
select public._probe('sus_non_manager', $sql$
  select 1 from public.suspend_member('17a00001-0000-0000-0000-000000000001')
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('sus_self', $sql$
  select 1 from public.suspend_member('17a00003-0000-0000-0000-000000000003')
$sql$);
select public._probe('sus_no_report', $sql$
  select 1 from public.suspend_member('17a00007-0000-0000-0000-000000000007')
$sql$);
select public._probe('sus_invented', $sql$
  select 1 from public.suspend_member('17afffff-0000-0000-0000-0000000000ff')
$sql$);
select public._probe('sus_null', $sql$
  select 1 from public.suspend_member(null)
$sql$);
select public._probe('sus_manager_target', $sql$
  select 1 from public.suspend_member('17a00005-0000-0000-0000-000000000005')
$sql$);
select public._probe('sus_admin_target', $sql$
  select 1 from public.suspend_member('17a00006-0000-0000-0000-000000000006')
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('sus_admin_by_admin', $sql$
  select 1 from public.suspend_member('17a00006-0000-0000-0000-000000000006')
$sql$);
select public._probe('sus_self_admin', $sql$
  select 1 from public.suspend_member('17a00004-0000-0000-0000-000000000004')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'mg_untouched', coalesce((select (p.suspended_at is null) from public.profiles p where p.id = '17a00005-0000-0000-0000-000000000005')::text, '<null>');
insert into public._fixture (k, v)
select 'ag_untouched', coalesce((select (p.suspended_at is null) from public.profiles p where p.id = '17a00006-0000-0000-0000-000000000006')::text, '<null>');

-- -- 3. A manager suspends S
set local request.jwt.claims =
  '{"sub":"17a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('sus_ok', $sql$
  select d.owner_email || '|' || d.owner_name from public.suspend_member('17a00001-0000-0000-0000-000000000001') d
$sql$);
reset role;
insert into public._fixture (k, v)
select 's_suspended', coalesce((select (p.suspended_at is not null) from public.profiles p where p.id = '17a00001-0000-0000-0000-000000000001')::text, '<null>');
insert into public._fixture (k, v)
select 'susp_active_rows', coalesce((select count(*) from public.suspensions s where s.member_id = '17a00001-0000-0000-0000-000000000001' and s.lifted_at is null and s.suspended_by = '17a00003-0000-0000-0000-000000000003')::text, '<null>');
insert into public._fixture (k, v)
select 's_open_reports', coalesce((select count(*) from public.reports r where r.subject_id = '17a00001-0000-0000-0000-000000000001' and r.status = 'open')::text, '<null>');
insert into public._fixture (k, v)
select 's_actioned_reports', coalesce((select count(*) from public.reports r where r.subject_id = '17a00001-0000-0000-0000-000000000001' and r.status = 'actioned' and r.closed_by = '17a00003-0000-0000-0000-000000000003')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"17a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('sus_again', $sql$
  select 1 from public.suspend_member('17a00001-0000-0000-0000-000000000001')
$sql$);
reset role;
insert into public.reports (reporter_id, item_type, subject_id, reason) values ('17a00007-0000-0000-0000-000000000007', 'person', '17a00001-0000-0000-0000-000000000001', 'spam_scam');
set local request.jwt.claims =
  '{"sub":"17a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('sus_already', $sql$
  select 1 from public.suspend_member('17a00001-0000-0000-0000-000000000001')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'susp_rows_after_refusal', coalesce((select count(*) from public.suspensions s where s.member_id = '17a00001-0000-0000-0000-000000000001')::text, '<null>');
delete from public.reports where reporter_id = '17a00007-0000-0000-0000-000000000007' and subject_id = '17a00001-0000-0000-0000-000000000001';

-- -- 4. What a suspended member can and cannot do
set local request.jwt.claims =
  '{"sub":"17a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('s_reads_own_row', $sql$
  select (p.suspended_at is not null)::text from public.profiles p where p.id = '17a00001-0000-0000-0000-000000000001'
$sql$);
select public._probe_value('s_is_member', $sql$
  select public.is_member()::text
$sql$);
select public._probe('s_matches', $sql$
  select 1 from public.my_matches() limit 1
$sql$);
select public._probe('s_block', $sql$
  select public.block_member('artist', '17a00002-0000-0000-0000-000000000002')
$sql$);
select public._probe('s_report', $sql$
  select public.file_report('artist', '17a00002-0000-0000-0000-000000000002'::uuid, 'spam_scam', null, false)
$sql$);
select public._probe('s_photo_visibility', $sql$
  select public.set_photo_visibility(1, 'matches')
$sql$);
select public._probe('s_update_name', $sql$
  update public.profiles set display_name = 'T17 Renamed' where id = '17a00001-0000-0000-0000-000000000001'
$sql$);
reset role;
insert into public._fixture (k, v)
select 's_name_after', coalesce((select p.display_name from public.profiles p where p.id = '17a00001-0000-0000-0000-000000000001')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"17a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('s_write_suspended_at', $sql$
  update public.profiles set suspended_at = null where id = '17a00001-0000-0000-0000-000000000001'
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('l_write_suspended_at', $sql$
  update public.profiles set suspended_at = now() where id = '17a00007-0000-0000-0000-000000000007'
$sql$);
select public._probe('l_write_suspension_direct', $sql$
  select private.write_suspension('17a00001-0000-0000-0000-000000000001', '17a00003-0000-0000-0000-000000000003', false)
$sql$);
select public._probe('l_is_hidden_control', $sql$
  select private.is_hidden_from_me('17a00001-0000-0000-0000-000000000001')
$sql$);

-- -- 5. A suspended artist cannot publish
set local request.jwt.claims =
  '{"sub":"17a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('sus_sa', $sql$
  select d.owner_email from public.suspend_member('17a00002-0000-0000-0000-000000000002') d
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00002-0000-0000-0000-000000000002","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('sa_is_artist', $sql$
  select public.is_artist()::text
$sql$);
select public._probe('sa_publish', $sql$
  select public.publish_track('a', 'b', 'c', 'd', 'e', true)
$sql$);
select public._probe('sa_remove', $sql$
  select public.remove_my_track('17c00001-0000-0000-0000-000000000001')
$sql$);

-- -- 6. Hidden from everybody else, through the one helper
set local request.jwt.claims =
  '{"sub":"17a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('l_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '17a00002-0000-0000-0000-000000000002'
$sql$);
select public._probe_count('l_artist', $sql$
  select 1 from public.artists a where a.id = '17a00002-0000-0000-0000-000000000002'
$sql$);
select public._probe_value('l_slug', $sql$
  select (public.artist_share_slug('17a00002-0000-0000-0000-000000000002') is null)::text
$sql$);
select public._probe_value('l_photo_sa', $sql$
  select public.can_view_photo('17a00002-0000-0000-0000-000000000002/17f00002-0000-0000-0000-000000000002.webp')::text
$sql$);
select public._probe_value('l_photo_s', $sql$
  select public.can_view_photo('17a00001-0000-0000-0000-000000000001/17f00001-0000-0000-0000-000000000001.webp')::text
$sql$);
select public._probe('l_play', $sql$
  select public.record_play('17c00001-0000-0000-0000-000000000001')
$sql$);
select public._probe('l_ambient_play', $sql$
  select public.record_ambient_play('17c00001-0000-0000-0000-000000000001')
$sql$);
select public._probe('l_follow', $sql$
  insert into public.artist_follows (artist_id) values ('17a00002-0000-0000-0000-000000000002')
$sql$);
select public._probe_count('l_saved', $sql$
  select 1 from public.saved_tracks st where st.track_id = '17c00001-0000-0000-0000-000000000001'
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('u_post_has_s', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T17 Suspect'
$sql$);
select public._probe_count('u_post_has_sa', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T17 Suspect Artist'
$sql$);
select public._probe('u_decide_s', $sql$
  select 1 from public.decide_match((select f.v from public._fixture f where f.k = 'u_offer_s')::uuid, 'hi')
$sql$);
select public._probe('u_detail_s', $sql$
  select 1 from public.match_detail((select f.v from public._fixture f where f.k = 'u_offer_s')::uuid)
$sql$);
set local request.jwt.claims =
  '{"sub":"17a0000d-0000-0000-0000-00000000000d","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('k_post_conn_s', $sql$
  select 1 from public.my_connections() c where c.display_name = 'T17 Suspect'
$sql$);
reset role;
delete from public.match_offers where viewer_id = '17a00008-0000-0000-0000-000000000008';
set local request.jwt.claims =
  '{"sub":"17a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('u_rebuilt_has_v', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T17 Vee'
$sql$);
select public._probe_count('u_rebuilt_has_s', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T17 Suspect'
$sql$);
select public._probe_count('u_rebuilt_has_sa', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T17 Suspect Artist'
$sql$);
select public._probe_value('u_rebuilt_v_reason', $sql$
  select coalesce(m.reason, '<null>') from public.my_matches() m where m.display_name = 'T17 Vee'
$sql$);
reset role;
insert into public._fixture (k, v)
select 'u_offer_v2', coalesce((select mo.id from public.match_offers mo where mo.viewer_id = '17a00008-0000-0000-0000-000000000008' and mo.candidate_id = '17a00009-0000-0000-0000-000000000009')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"17a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('u_post_detail_artists', $sql$
  select jsonb_array_length(d.shared_artists)::text from public.match_detail((select f.v from public._fixture f where f.k = 'u_offer_v2')::uuid) d
$sql$);

-- -- 7. The manager's closed queue
set local request.jwt.claims =
  '{"sub":"17a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('q_s_outcome', $sql$
  select q.outcome from public.admin_reports_queue('closed') q where q.label = 'T17 Suspect'
$sql$);
select public._probe_value('q_s_suspended', $sql$
  select q.subject_suspended::text from public.admin_reports_queue('closed') q where q.label = 'T17 Suspect'
$sql$);

-- -- 8. A link whose owner is suspended is closed; nothing is deactivated
reset role;
insert into public._fixture (k, v)
select 's_slug', coalesce((select r.slug from public.referral_links r where r.owner_id = '17a00001-0000-0000-0000-000000000001' and r.kind = 'member')::text, '<null>');
insert into public._fixture (k, v)
select 'l_slug', coalesce((select r.slug from public.referral_links r where r.owner_id = '17a00007-0000-0000-0000-000000000007' and r.kind = 'member')::text, '<null>');
insert into public._fixture (k, v)
select 'terms_v', coalesce((select a.terms_version from public.app_settings a where a.id)::text, '<null>');
update public.app_settings set signups_open = true, max_members = 5000;
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe_value('ref_status_s', $sql$
  select public.referral_link_status((select f.v from public._fixture f where f.k = 's_slug'))->>'status'
$sql$);
select public._probe_value('ref_status_l', $sql$
  select public.referral_link_status((select f.v from public._fixture f where f.k = 'l_slug'))->>'status'
$sql$);
set local request.jwt.claims =
  '{"sub":"17b0000f-0000-0000-0000-00000000000f","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ref_redeem_s', $sql$
  select public.redeem_referral((select f.v from public._fixture f where f.k = 's_slug'), true, true, (select f.v from public._fixture f where f.k = 'terms_v'))
$sql$);
reset role;
insert into public._fixture (k, v)
select 's_link_active', coalesce((select r.active from public.referral_links r where r.owner_id = '17a00001-0000-0000-0000-000000000001' and r.kind = 'member')::text, '<null>');
update public.app_settings set max_members = (select count(*) from public.profiles p where p.suspended_at is null) + 1;
set local request.jwt.claims =
  '{"sub":"17b0000f-0000-0000-0000-00000000000f","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ref_cap_counts_suspended', $sql$
  select public.redeem_referral((select f.v from public._fixture f where f.k = 'l_slug'), true, true, (select f.v from public._fixture f where f.k = 'terms_v'))
$sql$);
reset role;
update public.app_settings set max_members = 5000;

-- -- 9. Only an admin lifts, and everything comes back
set local request.jwt.claims =
  '{"sub":"17a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('lift_non_admin', $sql$
  select 1 from public.lift_suspension('17a00001-0000-0000-0000-000000000001')
$sql$);
select public._probe('list_non_admin', $sql$
  select 1 from public.admin_suspended_members()
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('ad_list_suspended', $sql$
  select 1 from public.admin_suspended_members() s where s.display_name = 'T17 Suspect'
$sql$);
select public._probe('lift_not_suspended', $sql$
  select 1 from public.lift_suspension('17a00007-0000-0000-0000-000000000007')
$sql$);
select public._probe('lift_invented', $sql$
  select 1 from public.lift_suspension('17afffff-0000-0000-0000-0000000000ff')
$sql$);
select public._probe_value('lift_ok', $sql$
  select d.owner_email || '|' || d.owner_name from public.lift_suspension('17a00001-0000-0000-0000-000000000001') d
$sql$);
select public._probe('lift_again', $sql$
  select 1 from public.lift_suspension('17a00001-0000-0000-0000-000000000001')
$sql$);
select public._probe_value('lift_sa', $sql$
  select d.owner_email from public.lift_suspension('17a00002-0000-0000-0000-000000000002') d
$sql$);
reset role;
insert into public._fixture (k, v)
select 's_after_lift', coalesce((select (p.suspended_at is null) from public.profiles p where p.id = '17a00001-0000-0000-0000-000000000001')::text, '<null>');
insert into public._fixture (k, v)
select 'susp_history', coalesce((select (s.lifted_at is not null and s.lifted_by = '17a00004-0000-0000-0000-000000000004') from public.suspensions s where s.member_id = '17a00001-0000-0000-0000-000000000001')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"17a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('ad_list_after', $sql$
  select 1 from public.admin_suspended_members() s where s.display_name = 'T17 Suspect'
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('s_member_again', $sql$
  select public.is_member()::text
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00002-0000-0000-0000-000000000002","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('sa_artist_again', $sql$
  select public.is_artist()::text
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('l_tracks_back', $sql$
  select 1 from public.tracks t where t.artist_id = '17a00002-0000-0000-0000-000000000002'
$sql$);
select public._probe_count('l_artist_back', $sql$
  select 1 from public.artists a where a.id = '17a00002-0000-0000-0000-000000000002'
$sql$);
select public._probe_value('l_slug_back', $sql$
  select (public.artist_share_slug('17a00002-0000-0000-0000-000000000002') is not null)::text
$sql$);
select public._probe_value('l_photo_back', $sql$
  select public.can_view_photo('17a00002-0000-0000-0000-000000000002/17f00002-0000-0000-0000-000000000002.webp')::text
$sql$);
select public._probe_count('l_saved_back', $sql$
  select 1 from public.saved_tracks st where st.track_id = '17c00001-0000-0000-0000-000000000001'
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe_value('ref_status_s_after', $sql$
  select public.referral_link_status((select f.v from public._fixture f where f.k = 's_slug'))->>'status'
$sql$);
set local request.jwt.claims =
  '{"sub":"17b0000f-0000-0000-0000-00000000000f","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('ref_redeem_after', $sql$
  select public.redeem_referral((select f.v from public._fixture f where f.k = 's_slug'), true, true, (select f.v from public._fixture f where f.k = 'terms_v'))::text
$sql$);

-- -- 10. A second suspension is a second history row
set local request.jwt.claims =
  '{"sub":"17a0000a-0000-0000-0000-00000000000a","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('r_rep_s2', $sql$
  select public.file_report('offer', '17e00001-0000-0000-0000-000000000001'::uuid, 'spam_scam', null, false)::text
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('sus_s_again', $sql$
  select d.owner_name from public.suspend_member('17a00001-0000-0000-0000-000000000001') d
$sql$);
reset role;
insert into public._fixture (k, v)
select 'susp_history_rows', coalesce((select count(*) from public.suspensions s where s.member_id = '17a00001-0000-0000-0000-000000000001')::text, '<null>');
insert into public._fixture (k, v)
select 'susp_history_active', coalesce((select count(*) from public.suspensions s where s.member_id = '17a00001-0000-0000-0000-000000000001' and s.lifted_at is null)::text, '<null>');
select public._probe('ck_susp_duplicate_active', $sql$
  insert into public.suspensions (member_id, suspended_by) values ('17a00001-0000-0000-0000-000000000001', '17a00003-0000-0000-0000-000000000003')
$sql$);
select public._probe('ck_susp_lift_before_start', $sql$
  insert into public.suspensions (member_id, suspended_at, lifted_at) values ('17a0000a-0000-0000-0000-00000000000a', now(), now() - interval '1 day')
$sql$);

-- -- 11. A suspended manager or admin is neither
set local request.jwt.claims =
  '{"sub":"17a0000b-0000-0000-0000-00000000000b","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('sm_is_manager', $sql$
  select public.is_manager()::text
$sql$);
select public._probe('sm_queue', $sql$
  select 1 from public.admin_reports_queue('open') limit 1
$sql$);
set local request.jwt.claims =
  '{"sub":"17a0000c-0000-0000-0000-00000000000c","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('sd_is_admin', $sql$
  select public.is_admin()::text
$sql$);
select public._probe_value('sd_is_manager', $sql$
  select public.is_manager()::text
$sql$);
select public._probe('sd_lift', $sql$
  select 1 from public.lift_suspension('17a00001-0000-0000-0000-000000000001')
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('m_is_manager', $sql$
  select public.is_manager()::text
$sql$);
set local request.jwt.claims =
  '{"sub":"17a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('ad_is_admin', $sql$
  select public.is_admin()::text
$sql$);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_pre_has_s'),
  '1',
  'before: S is in U''s stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_pre_has_sa'),
  '1',
  'and so is the artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_pre_v_reason'),
  'You both follow T17 Suspect Act',
  'V''s card names the artist the two follow'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'k_pre_conn_s'),
  '1',
  'S is one of K''s connections'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_pre_detail_artists'),
  '1',
  'the expanded card lists the artist they share'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_pre_tracks'),
  '2',
  'a listener sees the artist''s two tracks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_pre_artist'),
  '1',
  'and the artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_pre_slug'),
  'true',
  'and a share link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_pre_photo'),
  'true',
  'and the artist''s photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_pre_saved'),
  '1',
  'and the listener''s saved track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sa_pre_is_artist'),
  'true',
  'the artist is an artist'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'r_rep_s')))::text,
  'true',
  'R reports S'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'r_rep_sa')))::text,
  'true',
  'R reports the artist'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'r_rep_mg')))::text,
  'true',
  'R reports a manager'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'r_rep_ag')))::text,
  'true',
  'R reports an admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_non_manager'),
  'P0026',
  'a member cannot suspend'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_self'),
  'P0064',
  'nobody suspends themselves'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_no_report'),
  'P0056',
  'nobody is suspended without an open report'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_invented'),
  'P0056',
  'or one who does not exist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_null'),
  'P0056',
  'or null'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_manager_target'),
  'P0063',
  'a manager must be demoted first'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_admin_target'),
  'P0063',
  'and so must an admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_admin_by_admin'),
  'P0063',
  'even by an admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_self_admin'),
  'P0064',
  'an admin cannot suspend themselves either'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'mg_untouched'),
  'true',
  'the refused manager is untouched'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'ag_untouched'),
  'true',
  'and the refused admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_ok'),
  't17.1@example.edu|T17 Suspect',
  'a suspension returns the member''s address and name, never a reporter'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 's_suspended'),
  'true',
  'the profile is suspended'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'susp_active_rows'),
  '1',
  'one history row, by the manager'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 's_open_reports'),
  '0',
  'their open reports are closed'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 's_actioned_reports'),
  '1',
  'as actioned, by the manager'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_again'),
  'P0056',
  'suspending again has no open report to act on'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_already'),
  'P0061',
  'and with one, an already suspended member is refused'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'susp_rows_after_refusal'),
  '1',
  'and no second history row was written'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_reads_own_row'),
  'true',
  'a suspended member can read their own suspended_at'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_is_member'),
  'false',
  'and is not a member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_matches'),
  'P0031',
  'so the stack refuses them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_block'),
  'P0031',
  'and a block'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_report'),
  'P0031',
  'and a report'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_photo_visibility'),
  'P0002',
  'and a photo setting'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_update_name'),
  'ok',
  'an edit of their own profile runs'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 's_name_after'),
  'T17 Suspect',
  'and changes nothing'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_write_suspended_at'),
  '42501',
  'a suspended member cannot clear suspended_at'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_write_suspended_at'),
  '42501',
  'and nobody can write it from a client'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_write_suspension_direct'),
  '42501',
  'the one writer is not callable from a client'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_is_hidden_control'),
  'ok',
  'the policy helper is'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_sa'),
  't17.2@example.edu',
  'a manager suspends the artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sa_is_artist'),
  'false',
  'a suspended artist is not an artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sa_publish'),
  'P0002',
  'and cannot publish'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sa_remove'),
  'P0002',
  'or remove a track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_tracks'),
  '0',
  'a listener no longer sees a suspended artist''s tracks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_artist'),
  '0',
  'or the artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_slug'),
  'true',
  'or a share link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_photo_sa'),
  'false',
  'or their photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_photo_s'),
  'false',
  'or a suspended member''s'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_play'),
  'P0009',
  'or can play a track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_ambient_play'),
  'P0009',
  'or log an ambient play'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_follow'),
  '42501',
  'or follow them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_saved'),
  '0',
  'and the saved track is filtered'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_post_has_s'),
  '0',
  'a cached stack no longer shows the suspended member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_post_has_sa'),
  '0',
  'or the suspended artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_decide_s'),
  'P0047',
  'a card for a suspended member cannot be decided'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_detail_s'),
  'P0047',
  'or opened'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'k_post_conn_s'),
  '0',
  'a suspended member leaves the connections'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_rebuilt_has_v'),
  '1',
  'a rebuilt stack still has the member who is not suspended'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_rebuilt_has_s'),
  '0',
  'and not the suspended one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_rebuilt_has_sa'),
  '0',
  'or the artist'
);

insert into _tap (line)
select is(
  (((select r.outcome not like '%Suspect Act%' from public._role_probe r where r.case_name = 'u_rebuilt_v_reason')))::text,
  'true',
  'a rebuilt card does not name the suspended artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_post_detail_artists'),
  '0',
  'the expanded card lists no suspended artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_s_outcome'),
  'actioned',
  'the closed queue records the outcome'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_s_suspended'),
  'true',
  'and that the person is suspended'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ref_status_s'),
  'closed',
  'a link whose owner is suspended is closed'
);

insert into _tap (line)
select is(
  (((select r.outcome <> 'closed' from public._role_probe r where r.case_name = 'ref_status_l')))::text,
  'true',
  'an unsuspended owner''s link is not'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ref_redeem_s'),
  'P0018',
  'redeeming it is refused as inactive'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 's_link_active'),
  'true',
  'and the link''s own active flag is untouched'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ref_cap_counts_suspended'),
  'P0021',
  'a suspended member still holds a seat under the cap'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'lift_non_admin'),
  'P0027',
  'a manager cannot lift'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'list_non_admin'),
  'P0027',
  'or list the suspended'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ad_list_suspended'),
  '1',
  'an admin lists the suspended member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'lift_not_suspended'),
  'P0062',
  'lifting somebody who is not suspended is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'lift_invented'),
  'P0062',
  'and somebody who does not exist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'lift_ok'),
  't17.1@example.edu|T17 Suspect',
  'an admin lifts, and the member is named for the notice'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'lift_again'),
  'P0062',
  'and cannot lift twice'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'lift_sa'),
  't17.2@example.edu',
  'the artist too'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 's_after_lift'),
  'true',
  'the profile is active'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'susp_history'),
  'true',
  'the history records who lifted it, and when'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ad_list_after'),
  '0',
  'and the list no longer holds them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_member_again'),
  'true',
  'the member is a member again'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sa_artist_again'),
  'true',
  'and the artist an artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_tracks_back'),
  '2',
  'their tracks are back'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_artist_back'),
  '1',
  'and their page'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_slug_back'),
  'true',
  'and the share link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_photo_back'),
  'true',
  'and the photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_saved_back'),
  '1',
  'and the listener''s saved track'
);

insert into _tap (line)
select is(
  (((select r.outcome <> 'closed' from public._role_probe r where r.case_name = 'ref_status_s_after')))::text,
  'true',
  'the link opens again'
);

insert into _tap (line)
select is(
  (((select r.outcome <> 'P0018' from public._role_probe r where r.case_name = 'ref_redeem_after')))::text,
  'true',
  'and can be redeemed'
);

insert into _tap (line)
select is(
  (((select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'r_rep_s2')))::text,
  'true',
  'a new report on the same person lands once they are active'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sus_s_again'),
  'T17 Suspect',
  'and the second suspension goes through'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'susp_history_rows'),
  '2',
  'as a second history row'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'susp_history_active'),
  '1',
  'of which one is active'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_susp_duplicate_active'),
  '23505',
  'two active suspensions for one member are refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ck_susp_lift_before_start'),
  '23514',
  'a suspension cannot be lifted before it began'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sm_is_manager'),
  'false',
  'a suspended manager is not a manager'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sm_queue'),
  'P0026',
  'and cannot read the queue'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sd_is_admin'),
  'false',
  'a suspended admin is not an admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sd_is_manager'),
  'false',
  'nor a manager'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sd_lift'),
  'P0027',
  'and cannot lift'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_is_manager'),
  'true',
  'an unsuspended manager is one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ad_is_admin'),
  'true',
  'and an unsuspended admin'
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
