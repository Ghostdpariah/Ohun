-- pgTAP: blocks, and every place a block has to filter (0029).
--
-- RUN THIS AFTER 0029. Against a database without it, every assertion fails
-- (42883 no such function, or 3F000 no such schema).
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: the fixture members, artists, tracks, photos, follows,
-- saves, offers, decisions and blocks, the referral links the 0016 triggers
-- create, the probe tables and the temp table. Nothing is kept. That RAISE is
-- also how the results reach you: the Supabase SQL Editor shows only the last
-- statement's result, so every assertion appends a line to a temp table and the
-- exception message carries the whole transcript.
--
-- Any line starting "not ok" is a failure, and the line after it says which.
--
-- MUST run inside a transaction. This file writes auth.users, profiles,
-- artists, tracks, photos, follows, saves, offers, decisions and blocks, and
-- uses SET LOCAL ROLE, which outside a transaction is silently lost, so every
-- assertion would pass for the wrong reason.
--
-- ---------------------------------------------------------------------------
-- HOW IT IS BUILT, because most of it is the same four lines repeated
--
-- Every case is a PROBE: it runs as a named role and records either 'ok', a
-- SQLSTATE, a count or a value, and the assertions read those back at the end.
-- That is test 14's shape, for test 14's reasons. Two traps are written around:
--
--   1. blocks, match_offers, match_decisions, profile_photos and track_plays
--      have no client grants, so a probe reading one as `authenticated` would
--      record 42501 from the select instead of the answer (docs/SECURITY.md
--      lesson 3). Offer ids and block ids are read AS THE OWNER into
--      public._fixture, and the probes use them from there. The one case that
--      WANTS the 42501 is a_blocks_table_closed.
--   2. The assertions run as the owner. The last probe leaves a client role
--      active, and the assertions write a temp table that role cannot write
--      (test 08 died on exactly that), so a `reset role` precedes them.
--
-- WHAT A STACK IS COMPARED TO. my_matches() reads the whole database and the dev
-- database holds real members, so every stack assertion counts ONE named T15
-- fixture and never the stack's size (docs/STATUS.md, test 13). The one thing
-- this cannot protect against is a dev database with more than 50 members who
-- outrank the fixtures on score: a stack holds 50, and ties break by id.
--
-- THE STACKS ARE BUILT BEFORE THE FIRST BLOCK, on purpose. A, B and C each call
-- my_matches() while nothing is blocked, which caches offers, and the block
-- comes AFTER. That is the only way to test the case that matters most: a block
-- made while a stack is already cached must apply to the offers in it.
--
-- ---------------------------------------------------------------------------
-- What this file does NOT test, and why
--
-- The storage read policies. can_view_photo() is asserted directly, which is
-- what the avatars policy calls, and the audio policy follows the tracks policy
-- through its subquery. A storage.objects fixture cannot be cleaned up
-- (protect_delete, docs/SECURITY.md lesson 8).
--
-- That the private schema is not exposed by the API. That is a project setting,
-- not something SQL can observe; the apply steps carry a query for it. What IS
-- asserted is that the four helpers are not in public, that two of them have no
-- grant, and that anon cannot reach the schema.
--
-- Two simultaneous blocks of the same pair. A single session cannot block
-- against itself.
--
-- Suspension. It is 0030, and lands by redefining private.is_hidden_from_me().
-- ---------------------------------------------------------------------------

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(117);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   A, B, C     members who match on Afrobeats, so each is in the others'
--               stacks. A and B block each other in phase 4; C is the bystander
--   R, R2       artists with 6 and 2 tracks, who follow each other
--   L, L3, CT   listeners: L blocks R, R blocks L3, CT is the control
--   N1, N2      a mutual pair, each with an everyone photo and a matches photo
--   X, Y        X said hi to Y long ago; X blocks and unblocks Y
--   P, Q        a mutual-hello CONTROL with no block in the history
--   U, V        a member and an artist who match on Afrobeats: U blocks V from
--               the ARTIST PAGE, then unblocks, and neither may return to the
--               other's stack. V is an artist, which is what makes the entry
--               point the artist page and not an offer
--   NM          signed in, NO profile
-- ---------------------------------------------------------------------------

delete from public.referral_links
 where owner_id in (
   '15a00001-0000-0000-0000-000000000001',
   '15a00002-0000-0000-0000-000000000002',
   '15a00003-0000-0000-0000-000000000003',
   '15a00004-0000-0000-0000-000000000004',
   '15a00005-0000-0000-0000-000000000005',
   '15a00006-0000-0000-0000-000000000006',
   '15a00007-0000-0000-0000-000000000007',
   '15a00008-0000-0000-0000-000000000008',
   '15a00009-0000-0000-0000-000000000009',
   '15a0000a-0000-0000-0000-00000000000a',
   '15a0000b-0000-0000-0000-00000000000b',
   '15a0000c-0000-0000-0000-00000000000c',
   '15a0000d-0000-0000-0000-00000000000d',
   '15a0000e-0000-0000-0000-00000000000e',
   '15a0000f-0000-0000-0000-00000000000f',
   '15a00010-0000-0000-0000-000000000010'
 );

delete from public.artists
 where id in (
   '15a00004-0000-0000-0000-000000000004',
   '15a00008-0000-0000-0000-000000000008',
   '15a00010-0000-0000-0000-000000000010'
 );

delete from auth.users
 where id in (
   '15a00001-0000-0000-0000-000000000001',
   '15a00002-0000-0000-0000-000000000002',
   '15a00003-0000-0000-0000-000000000003',
   '15a00004-0000-0000-0000-000000000004',
   '15a00005-0000-0000-0000-000000000005',
   '15a00006-0000-0000-0000-000000000006',
   '15a00007-0000-0000-0000-000000000007',
   '15a00008-0000-0000-0000-000000000008',
   '15a00009-0000-0000-0000-000000000009',
   '15a0000a-0000-0000-0000-00000000000a',
   '15a0000b-0000-0000-0000-00000000000b',
   '15a0000c-0000-0000-0000-00000000000c',
   '15a0000d-0000-0000-0000-00000000000d',
   '15a0000e-0000-0000-0000-00000000000e',
   '15a0000f-0000-0000-0000-00000000000f',
   '15a00010-0000-0000-0000-000000000010',
   '15b0000f-0000-0000-0000-00000000000f'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '15a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't15.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't15.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't15.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't15.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't15.5@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a00006-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 't15.6@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a00007-0000-0000-0000-000000000007', 'authenticated', 'authenticated', 't15.7@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a00008-0000-0000-0000-000000000008', 'authenticated', 'authenticated', 't15.8@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a00009-0000-0000-0000-000000000009', 'authenticated', 'authenticated', 't15.9@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a0000a-0000-0000-0000-00000000000a', 'authenticated', 'authenticated', 't15.10@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a0000b-0000-0000-0000-00000000000b', 'authenticated', 'authenticated', 't15.11@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a0000c-0000-0000-0000-00000000000c', 'authenticated', 'authenticated', 't15.12@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a0000d-0000-0000-0000-00000000000d', 'authenticated', 'authenticated', 't15.13@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a0000e-0000-0000-0000-00000000000e', 'authenticated', 'authenticated', 't15.14@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a0000f-0000-0000-0000-00000000000f', 'authenticated', 'authenticated', 't15.15@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15a00010-0000-0000-0000-000000000010', 'authenticated', 'authenticated', 't15.16@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '15b0000f-0000-0000-0000-00000000000f', 'authenticated', 'authenticated', 't15.17@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, whatsapp, instagram)
values
  ('15a00001-0000-0000-0000-000000000001', 'T15 Alpha', true, array['Afrobeats']::text[], '{}'::text[], false, null, null),
  ('15a00002-0000-0000-0000-000000000002', 'T15 Bravo', true, array['Afrobeats']::text[], '{}'::text[], false, null, null),
  ('15a00003-0000-0000-0000-000000000003', 'T15 Charlie', true, array['Afrobeats']::text[], '{}'::text[], false, null, null),
  ('15a00004-0000-0000-0000-000000000004', 'T15 Radio Owner', true, array[]::text[], '{}'::text[], false, null, null),
  ('15a00005-0000-0000-0000-000000000005', 'T15 Listener', true, array[]::text[], '{}'::text[], false, null, null),
  ('15a00006-0000-0000-0000-000000000006', 'T15 Listener Three', true, array[]::text[], '{}'::text[], false, null, null),
  ('15a00007-0000-0000-0000-000000000007', 'T15 Control', true, array[]::text[], '{}'::text[], false, null, null),
  ('15a00008-0000-0000-0000-000000000008', 'T15 Radio Two Owner', true, array[]::text[], '{}'::text[], false, null, null),
  ('15a00009-0000-0000-0000-000000000009', 'T15 Nine', true, array[]::text[], '{}'::text[], false, '+2348010000009', null),
  ('15a0000a-0000-0000-0000-00000000000a', 'T15 Ten', true, array[]::text[], '{}'::text[], false, '+2348010000010', 't15_ten'),
  ('15a0000b-0000-0000-0000-00000000000b', 'T15 Xavier', true, array[]::text[], '{}'::text[], false, '+2348010000011', null),
  ('15a0000c-0000-0000-0000-00000000000c', 'T15 Yolanda', true, array[]::text[], '{}'::text[], false, null, null),
  ('15a0000d-0000-0000-0000-00000000000d', 'T15 Paul', true, array[]::text[], '{}'::text[], false, '+2348010000013', null),
  ('15a0000e-0000-0000-0000-00000000000e', 'T15 Quinn', true, array[]::text[], '{}'::text[], false, '+2348010000014', null),
  ('15a0000f-0000-0000-0000-00000000000f', 'T15 Uma', true, array['Afrobeats']::text[], '{}'::text[], false, null, null),
  ('15a00010-0000-0000-0000-000000000010', 'T15 Vera', true, array['Afrobeats']::text[], '{}'::text[], false, null, null);

insert into public.artists (id, artist_name)
values
  ('15a00004-0000-0000-0000-000000000004', 'T15 Radio Act'),
  ('15a00008-0000-0000-0000-000000000008', 'T15 Radio Two Act'),
  ('15a00010-0000-0000-0000-000000000010', 'T15 Vera Act');

insert into public.tracks
  (id, artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status)
select
  ('15c' || lpad(to_hex(g.n), 5, '0') || '-0000-0000-0000-' || lpad(to_hex(g.n), 12, '0'))::uuid,
  g.artist_id,
  'T15 Track ' || g.n,
  'Gospel',
  g.artist_id::text || '/' || gen_random_uuid()::text || '.mp3',
  1024,
  now(),
  'published'
from (
  select n, '15a00004-0000-0000-0000-000000000004'::uuid as artist_id from generate_series(1, 6) as n
  union all
  select n, '15a00008-0000-0000-0000-000000000008'::uuid from generate_series(11, 12) as n
) g;

-- profile_photos has NO client grants (0022), so this runs as the owner. The ids
-- are explicit because `path` is GENERATED from user_id and id.
insert into public.profile_photos (id, user_id, position, visibility)
values
  ('15f00001-0000-0000-0000-000000000001', '15a00001-0000-0000-0000-000000000001', 1, 'everyone'),
  ('15f00002-0000-0000-0000-000000000002', '15a00001-0000-0000-0000-000000000001', 2, 'matches'),
  ('15f00003-0000-0000-0000-000000000003', '15a00002-0000-0000-0000-000000000002', 1, 'everyone'),
  ('15f00004-0000-0000-0000-000000000004', '15a00002-0000-0000-0000-000000000002', 2, 'matches'),
  ('15f00005-0000-0000-0000-000000000005', '15a00003-0000-0000-0000-000000000003', 1, 'everyone'),
  ('15f00006-0000-0000-0000-000000000006', '15a00004-0000-0000-0000-000000000004', 1, 'everyone'),
  ('15f00007-0000-0000-0000-000000000007', '15a00009-0000-0000-0000-000000000009', 1, 'everyone'),
  ('15f00008-0000-0000-0000-000000000008', '15a00009-0000-0000-0000-000000000009', 2, 'matches'),
  ('15f00009-0000-0000-0000-000000000009', '15a0000a-0000-0000-0000-00000000000a', 1, 'everyone'),
  ('15f0000a-0000-0000-0000-00000000000a', '15a0000a-0000-0000-0000-00000000000a', 2, 'matches'),
  ('15f0000b-0000-0000-0000-00000000000b', '15a0000f-0000-0000-0000-00000000000f', 1, 'everyone'),
  ('15f0000c-0000-0000-0000-00000000000c', '15a00010-0000-0000-0000-000000000010', 1, 'everyone');

-- L and L3 follow R, and the two artists follow each other. L has saved R's
-- first track. All of it is written as the owner.
insert into public.artist_follows (user_id, artist_id)
values
  ('15a00005-0000-0000-0000-000000000005', '15a00004-0000-0000-0000-000000000004'),
  ('15a00006-0000-0000-0000-000000000006', '15a00004-0000-0000-0000-000000000004'),
  ('15a00004-0000-0000-0000-000000000004', '15a00008-0000-0000-0000-000000000008'),
  ('15a00008-0000-0000-0000-000000000008', '15a00004-0000-0000-0000-000000000004');

insert into public.saved_tracks (user_id, track_id)
values ('15a00005-0000-0000-0000-000000000005', '15c00001-0000-0000-0000-000000000001');

-- Connections and hellos. N1 and N2 said hi to each other. X said hi to Y, and Y
-- has not answered. P said hi to Q, and Q has not answered.
insert into public.match_decisions (id, viewer_id, candidate_id, decision)
values
  ('15d00001-0000-0000-0000-000000000001', '15a00009-0000-0000-0000-000000000009', '15a0000a-0000-0000-0000-00000000000a', 'hi'),
  ('15d00002-0000-0000-0000-000000000002', '15a0000a-0000-0000-0000-00000000000a', '15a00009-0000-0000-0000-000000000009', 'hi'),
  ('15d00003-0000-0000-0000-000000000003', '15a0000b-0000-0000-0000-00000000000b', '15a0000c-0000-0000-0000-00000000000c', 'hi'),
  ('15d00004-0000-0000-0000-000000000004', '15a0000d-0000-0000-0000-00000000000d', '15a0000e-0000-0000-0000-00000000000e', 'hi');

-- Offers that my_matches() is not asked to build, inserted directly so the cases
-- that need one do not depend on the stack.
insert into public.match_offers (id, viewer_id, candidate_id, rank, score, reason)
values
  ('15e00001-0000-0000-0000-000000000001', '15a0000b-0000-0000-0000-00000000000b', '15a0000c-0000-0000-0000-00000000000c', 1, 1, 'T15 reason'),
  ('15e00002-0000-0000-0000-000000000002', '15a0000c-0000-0000-0000-00000000000c', '15a0000b-0000-0000-0000-00000000000b', 1, 1, 'T15 reason'),
  ('15e00003-0000-0000-0000-000000000003', '15a0000e-0000-0000-0000-00000000000e', '15a0000d-0000-0000-0000-00000000000d', 1, 1, 'T15 reason');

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

-- -- 1. Before any block: A and B each build a stack with the other in it

set local request.jwt.claims =
  '{"sub":"15a00001-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('a_pre_stack_has_b', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Bravo'
$sql$);

select public._probe_value('a_pre_sees_b_photo', $sql$
  select public.can_view_photo('15a00002-0000-0000-0000-000000000002/15f00003-0000-0000-0000-000000000003.webp')::text
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00002-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('b_pre_stack_has_a', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Alpha'
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00003-0000-0000-0000-000000000003","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('c_pre_sees_b_photo', $sql$
  select public.can_view_photo('15a00002-0000-0000-0000-000000000002/15f00003-0000-0000-0000-000000000003.webp')::text
$sql$);

reset role;

insert into public._fixture (k, v)
select 'off_ab', mo.id::text from public.match_offers mo where mo.viewer_id = '15a00001-0000-0000-0000-000000000001' and mo.candidate_id = '15a00002-0000-0000-0000-000000000002';

insert into public._fixture (k, v)
select 'off_ac', mo.id::text from public.match_offers mo where mo.viewer_id = '15a00001-0000-0000-0000-000000000001' and mo.candidate_id = '15a00003-0000-0000-0000-000000000003';

insert into public._fixture (k, v)
select 'off_ba', mo.id::text from public.match_offers mo where mo.viewer_id = '15a00002-0000-0000-0000-000000000002' and mo.candidate_id = '15a00001-0000-0000-0000-000000000001';

-- -- 2. block_member: the refusals, then the block, then a repeat

set local request.jwt.claims =
  '{"sub":"15a00001-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('block_bad_source', $sql$
  select public.block_member('banana', (select f.v from public._fixture f where f.k = 'off_ab')::uuid)
$sql$);

select public._probe('block_invented_offer', $sql$
  select public.block_member('offer', '15ffffff-0000-0000-0000-0000000000ff')
$sql$);

select public._probe('block_other_viewers_offer', $sql$
  select public.block_member('offer', (select f.v from public._fixture f where f.k = 'off_ba')::uuid)
$sql$);

select public._probe_value('block_ab', $sql$
  select public.block_member('offer', (select f.v from public._fixture f where f.k = 'off_ab')::uuid)::text
$sql$);

select public._probe_value('block_ab_again', $sql$
  select public.block_member('offer', (select f.v from public._fixture f where f.k = 'off_ab')::uuid)::text
$sql$);



set local request.jwt.claims =
  '{"sub":"15b0000f-0000-0000-0000-00000000000f","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('block_non_member', $sql$
  select public.block_member('offer', (select f.v from public._fixture f where f.k = 'off_ab')::uuid)
$sql$);

reset role;

insert into public._fixture (k, v)
select 'blk_ab', b.id::text from public.blocks b where b.blocker_id = '15a00001-0000-0000-0000-000000000001' and b.blocked_id = '15a00002-0000-0000-0000-000000000002' and b.unblocked_at is null;

-- Captured NOW, right after the repeated block_member call, because phase 4 adds
-- a second A->B row on purpose (reblock_ab). Counting at the end of the file
-- would count that row too, and would not be testing the repeat at all.
insert into public._fixture (k, v)
select 'blk_ab_rows_after_repeat', count(*)::text from public.blocks b where b.blocker_id = '15a00001-0000-0000-0000-000000000001' and b.blocked_id = '15a00002-0000-0000-0000-000000000002';

-- -- 3. A has blocked B: A's side

set local request.jwt.claims =
  '{"sub":"15a00001-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('a_stack_no_b', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Bravo'
$sql$);

select public._probe_count('a_stack_keeps_c', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Charlie'
$sql$);

select public._probe_value('a_sees_b_photo', $sql$
  select public.can_view_photo('15a00002-0000-0000-0000-000000000002/15f00003-0000-0000-0000-000000000003.webp')::text
$sql$);

select public._probe_count('a_artist_photo_path_b', $sql$
  select 1 where public.artist_photo_path('15a00002-0000-0000-0000-000000000002') is null
$sql$);

select public._probe('a_detail_b', $sql$
  select 1 from public.match_detail((select f.v from public._fixture f where f.k = 'off_ab')::uuid)
$sql$);

select public._probe('a_detail_c_control', $sql$
  select 1 from public.match_detail((select f.v from public._fixture f where f.k = 'off_ac')::uuid)
$sql$);

select public._probe('a_decide_b', $sql$
  select 1 from public.decide_match((select f.v from public._fixture f where f.k = 'off_ab')::uuid, 'hi')
$sql$);

select public._probe_count('a_blocks_list', $sql$
  select 1 from public.my_blocks()
$sql$);

select public._probe_value('a_blocks_name', $sql$
  select b.display_name from public.my_blocks() b limit 1
$sql$);

-- -- 3b. B's side: the same wall, the other way round, and B is never told

set local request.jwt.claims =
  '{"sub":"15a00002-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('b_stack_no_a', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Alpha'
$sql$);

select public._probe_count('b_stack_keeps_c', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Charlie'
$sql$);

select public._probe_value('b_sees_a_photo', $sql$
  select public.can_view_photo('15a00001-0000-0000-0000-000000000001/15f00001-0000-0000-0000-000000000001.webp')::text
$sql$);

select public._probe('b_decide_a', $sql$
  select 1 from public.decide_match((select f.v from public._fixture f where f.k = 'off_ba')::uuid, 'hi')
$sql$);

select public._probe_count('b_blocks_list_empty', $sql$
  select 1 from public.my_blocks()
$sql$);

-- -- 3c. A bystander is untouched

set local request.jwt.claims =
  '{"sub":"15a00003-0000-0000-0000-000000000003","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('c_sees_b_photo', $sql$
  select public.can_view_photo('15a00002-0000-0000-0000-000000000002/15f00003-0000-0000-0000-000000000003.webp')::text
$sql$);

select public._probe_count('c_stack_has_both', $sql$
  select 1 from public.my_matches() m where m.display_name in ('T15 Alpha', 'T15 Bravo')
$sql$);

reset role;

-- -- 4. B blocks A as well, so the pair has two active blocks

set local request.jwt.claims =
  '{"sub":"15a00002-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('block_ba', $sql$
  select public.block_member('offer', (select f.v from public._fixture f where f.k = 'off_ba')::uuid)::text
$sql$);

reset role;

insert into public._fixture (k, v)
select 'blk_ba', b.id::text from public.blocks b where b.blocker_id = '15a00002-0000-0000-0000-000000000002' and b.blocked_id = '15a00001-0000-0000-0000-000000000001' and b.unblocked_at is null;



set local request.jwt.claims =
  '{"sub":"15a00001-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('unblock_ab', $sql$
  select public.unblock_member((select f.v from public._fixture f where f.k = 'blk_ab')::uuid)
$sql$);

select public._probe_count('a_stack_still_no_b', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Bravo'
$sql$);

select public._probe_value('a_sees_b_photo_still_hidden', $sql$
  select public.can_view_photo('15a00002-0000-0000-0000-000000000002/15f00003-0000-0000-0000-000000000003.webp')::text
$sql$);

select public._probe('unblock_not_mine', $sql$
  select public.unblock_member((select f.v from public._fixture f where f.k = 'blk_ba')::uuid)
$sql$);

select public._probe('unblock_again', $sql$
  select public.unblock_member((select f.v from public._fixture f where f.k = 'blk_ab')::uuid)
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00002-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('unblock_ba', $sql$
  select public.unblock_member((select f.v from public._fixture f where f.k = 'blk_ba')::uuid)
$sql$);

select public._probe_value('b_sees_a_photo_again', $sql$
  select public.can_view_photo('15a00001-0000-0000-0000-000000000001/15f00001-0000-0000-0000-000000000001.webp')::text
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00001-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

-- Both blocks are lifted, so no ACTIVE block remains. B must still stay out of A's
-- cached stack: a pair that has EVER had a block never returns to a stack, and
-- my_matches() filters the cached offer on read for exactly that reason (0029,
-- M5 ruling 2). The expected count is 0, not 1.
select public._probe_count('a_stack_no_b_after_unblock', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Bravo'
$sql$);

select public._probe_value('a_sees_b_photo_again', $sql$
  select public.can_view_photo('15a00002-0000-0000-0000-000000000002/15f00003-0000-0000-0000-000000000003.webp')::text
$sql$);

select public._probe_value('reblock_ab', $sql$
  select public.block_member('offer', (select f.v from public._fixture f where f.k = 'off_ab')::uuid)::text
$sql$);

reset role;

-- -- 5. L follows artist R and saved one of R's tracks. Controls first.

set local request.jwt.claims =
  '{"sub":"15a00005-0000-0000-0000-000000000005","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('l_pre_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);

select public._probe_count('l_pre_artist_row', $sql$
  select 1 from public.artists a where a.id = '15a00004-0000-0000-0000-000000000004'
$sql$);

select public._probe_count('l_pre_saves', $sql$
  select 1 from public.saved_tracks
$sql$);

select public._probe_count('l_pre_queue_r', $sql$
  select 1 from public.ambient_queue() q where q.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00006-0000-0000-0000-000000000006","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('l3_pre_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00007-0000-0000-0000-000000000007","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('ct_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);

select public._probe('ct_play_r', $sql$
  select public.record_play('15c00001-0000-0000-0000-000000000001')
$sql$);

select public._probe_count('ct_share_slug', $sql$
  select 1 where public.artist_share_slug('15a00004-0000-0000-0000-000000000004') is not null
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00004-0000-0000-0000-000000000004","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('block_self_artist', $sql$
  select public.block_member('artist', '15a00004-0000-0000-0000-000000000004')
$sql$);

select public._probe_value('r_blocks_r2', $sql$
  select public.block_member('artist', '15a00008-0000-0000-0000-000000000008')::text
$sql$);

-- -- 5b. L blocks the artist

set local request.jwt.claims =
  '{"sub":"15a00005-0000-0000-0000-000000000005","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('block_artist', $sql$
  select public.block_member('artist', '15a00004-0000-0000-0000-000000000004')::text
$sql$);

reset role;

insert into public._fixture (k, v)
select 'blk_lr', b.id::text from public.blocks b where b.blocker_id = '15a00005-0000-0000-0000-000000000005' and b.blocked_id = '15a00004-0000-0000-0000-000000000004' and b.unblocked_at is null;



set local request.jwt.claims =
  '{"sub":"15a00005-0000-0000-0000-000000000005","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('l_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);

select public._probe_count('l_artist_row', $sql$
  select 1 from public.artists a where a.id = '15a00004-0000-0000-0000-000000000004'
$sql$);

select public._probe_count('l_saves_filtered', $sql$
  select 1 from public.saved_tracks
$sql$);

select public._probe_count('l_queue_r', $sql$
  select 1 from public.ambient_queue() q where q.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);

select public._probe('l_play_r', $sql$
  select public.record_play('15c00001-0000-0000-0000-000000000001')
$sql$);

select public._probe('l_ambient_play_r', $sql$
  select public.record_ambient_play('15c00001-0000-0000-0000-000000000001')
$sql$);

select public._probe('l_tap_r', $sql$
  select public.log_ambient_tap('15c00001-0000-0000-0000-000000000001')
$sql$);

select public._probe_count('l_share_slug', $sql$
  select 1 where public.artist_share_slug('15a00004-0000-0000-0000-000000000004') is null
$sql$);

select public._probe_count('l_artist_photo', $sql$
  select 1 where public.artist_photo_path('15a00004-0000-0000-0000-000000000004') is null
$sql$);

select public._probe('l_follow_attempt', $sql$
  insert into public.artist_follows (artist_id) values ('15a00004-0000-0000-0000-000000000004')
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00004-0000-0000-0000-000000000004","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('r_own_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);

reset role;

insert into public.match_offers (id, viewer_id, candidate_id, rank, score, reason)
values ('15e00004-0000-0000-0000-000000000004', '15a00004-0000-0000-0000-000000000004', '15a00006-0000-0000-0000-000000000006', 1, 1, 'T15 reason');

-- -- 5c. R blocks listener L3 from an offer: the artist-blocks-member direction

set local request.jwt.claims =
  '{"sub":"15a00004-0000-0000-0000-000000000004","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('r_blocks_l3', $sql$
  select public.block_member('offer', '15e00004-0000-0000-0000-000000000004')::text
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00006-0000-0000-0000-000000000006","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('l3_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);

select public._probe_count('l3_queue_r', $sql$
  select 1 from public.ambient_queue() q where q.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);

-- -- 5d. Two artists: R blocked R2 above

set local request.jwt.claims =
  '{"sub":"15a00004-0000-0000-0000-000000000004","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('r_sees_r2_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '15a00008-0000-0000-0000-000000000008'
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00008-0000-0000-0000-000000000008","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('r2_sees_r_tracks', $sql$
  select 1 from public.tracks t where t.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);

reset role;

-- -- 5e. Unblocking brings the saves back, and nothing else

set local request.jwt.claims =
  '{"sub":"15a00005-0000-0000-0000-000000000005","role":"authenticated"}';

reset role;
set local role authenticated;

reset role;



set local request.jwt.claims =
  '{"sub":"15a00005-0000-0000-0000-000000000005","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('unblock_lr', $sql$
  select public.unblock_member((select f.v from public._fixture f where f.k = 'blk_lr')::uuid)
$sql$);

select public._probe_count('l_saves_back', $sql$
  select 1 from public.saved_tracks
$sql$);

select public._probe_count('l_tracks_back', $sql$
  select 1 from public.tracks t where t.artist_id = '15a00004-0000-0000-0000-000000000004'
$sql$);

reset role;

-- -- 6. N1 and N2 are connected

set local request.jwt.claims =
  '{"sub":"15a00009-0000-0000-0000-000000000009","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('n1_conn_pre', $sql$
  select 1 from public.my_connections() c where c.display_name = 'T15 Ten'
$sql$);

select public._probe_value('n1_sees_n2_matches_photo', $sql$
  select public.can_view_photo('15a0000a-0000-0000-0000-00000000000a/15f0000a-0000-0000-0000-00000000000a.webp')::text
$sql$);



set local request.jwt.claims =
  '{"sub":"15a0000a-0000-0000-0000-00000000000a","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('n2_conn_pre', $sql$
  select 1 from public.my_connections() c where c.display_name = 'T15 Nine'
$sql$);

-- -- 6b. N1 blocks N2 from the connection

set local request.jwt.claims =
  '{"sub":"15a00009-0000-0000-0000-000000000009","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('n1_wrong_connection', $sql$
  select public.block_member('connection', '15d00002-0000-0000-0000-000000000002')
$sql$);

select public._probe_value('n1_block_n2', $sql$
  select public.block_member('connection', '15d00001-0000-0000-0000-000000000001')::text
$sql$);

select public._probe_count('n1_conn_blocked', $sql$
  select 1 from public.my_connections() c where c.display_name = 'T15 Ten'
$sql$);

select public._probe_value('n1_n2_matches_photo_blocked', $sql$
  select public.can_view_photo('15a0000a-0000-0000-0000-00000000000a/15f0000a-0000-0000-0000-00000000000a.webp')::text
$sql$);



set local request.jwt.claims =
  '{"sub":"15a0000a-0000-0000-0000-00000000000a","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('n2_conn_blocked', $sql$
  select 1 from public.my_connections() c where c.display_name = 'T15 Nine'
$sql$);

select public._probe_value('n2_sees_n1_matches_photo_blocked', $sql$
  select public.can_view_photo('15a00009-0000-0000-0000-000000000009/15f00008-0000-0000-0000-000000000008.webp')::text
$sql$);

reset role;

insert into public._fixture (k, v)
select 'blk_n1n2', b.id::text from public.blocks b where b.blocker_id = '15a00009-0000-0000-0000-000000000009' and b.blocked_id = '15a0000a-0000-0000-0000-00000000000a' and b.unblocked_at is null;

-- -- 6c. After the unblock the connection must STAY severed

set local request.jwt.claims =
  '{"sub":"15a00009-0000-0000-0000-000000000009","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('n1_unblock', $sql$
  select public.unblock_member((select f.v from public._fixture f where f.k = 'blk_n1n2')::uuid)
$sql$);

select public._probe_count('n1_conn_ever', $sql$
  select 1 from public.my_connections() c where c.display_name = 'T15 Ten'
$sql$);

select public._probe_value('n1_n2_matches_photo_ever', $sql$
  select public.can_view_photo('15a0000a-0000-0000-0000-00000000000a/15f0000a-0000-0000-0000-00000000000a.webp')::text
$sql$);

select public._probe_value('n1_sees_n2_everyone_photo', $sql$
  select public.can_view_photo('15a0000a-0000-0000-0000-00000000000a/15f00009-0000-0000-0000-000000000009.webp')::text
$sql$);



set local request.jwt.claims =
  '{"sub":"15a0000a-0000-0000-0000-00000000000a","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('n2_conn_ever', $sql$
  select 1 from public.my_connections() c where c.display_name = 'T15 Nine'
$sql$);

-- -- 7. X said hi to Y long ago, then blocked and unblocked them

set local request.jwt.claims =
  '{"sub":"15a0000b-0000-0000-0000-00000000000b","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('x_block_y', $sql$
  select public.block_member('offer', '15e00001-0000-0000-0000-000000000001')::text
$sql$);

reset role;

insert into public._fixture (k, v)
select 'blk_xy', b.id::text from public.blocks b where b.blocker_id = '15a0000b-0000-0000-0000-00000000000b' and b.blocked_id = '15a0000c-0000-0000-0000-00000000000c' and b.unblocked_at is null;



set local request.jwt.claims =
  '{"sub":"15a0000b-0000-0000-0000-00000000000b","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('x_unblock_y', $sql$
  select public.unblock_member((select f.v from public._fixture f where f.k = 'blk_xy')::uuid)
$sql$);



set local request.jwt.claims =
  '{"sub":"15a0000c-0000-0000-0000-00000000000c","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('y_decide_after_ever', $sql$
  select d.mutual::text || '|' || coalesce(d.whatsapp, '<null>') from public.decide_match('15e00002-0000-0000-0000-000000000002', 'hi') d
$sql$);



set local request.jwt.claims =
  '{"sub":"15a0000e-0000-0000-0000-00000000000e","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('q_decide_control', $sql$
  select d.mutual::text || '|' || coalesce(d.whatsapp, '<null>') from public.decide_match('15e00003-0000-0000-0000-000000000003', 'hi') d
$sql$);

reset role;

-- -- 9. U and V each build a stack with the other in it, while nothing is blocked

set local request.jwt.claims =
  '{"sub":"15a0000f-0000-0000-0000-00000000000f","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('u_pre_stack_has_v', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Vera'
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00010-0000-0000-0000-000000000010","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('v_pre_stack_has_u', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Uma'
$sql$);

-- -- 9b. U blocks the artist from the artist page, then unblocks

set local request.jwt.claims =
  '{"sub":"15a0000f-0000-0000-0000-00000000000f","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('u_blocks_v', $sql$
  select public.block_member('artist', '15a00010-0000-0000-0000-000000000010')::text
$sql$);

reset role;

insert into public._fixture (k, v)
select 'blk_uv', b.id::text from public.blocks b where b.blocker_id = '15a0000f-0000-0000-0000-00000000000f' and b.blocked_id = '15a00010-0000-0000-0000-000000000010' and b.unblocked_at is null;



set local request.jwt.claims =
  '{"sub":"15a0000f-0000-0000-0000-00000000000f","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('u_unblocks_v', $sql$
  select public.unblock_member((select f.v from public._fixture f where f.k = 'blk_uv')::uuid)
$sql$);

select public._probe_count('u_cached_no_v', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Vera'
$sql$);

select public._probe_count('u_cached_keeps_c', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Charlie'
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00010-0000-0000-0000-000000000010","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('v_cached_no_u', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Uma'
$sql$);

reset role;

delete from public.match_offers mo
 where mo.viewer_id in ('15a0000f-0000-0000-0000-00000000000f', '15a00010-0000-0000-0000-000000000010');



set local request.jwt.claims =
  '{"sub":"15a0000f-0000-0000-0000-00000000000f","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('u_rebuilt_no_v', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Vera'
$sql$);

select public._probe_count('u_rebuilt_has_c', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Charlie'
$sql$);



set local request.jwt.claims =
  '{"sub":"15a00010-0000-0000-0000-000000000010","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('v_rebuilt_no_u', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Uma'
$sql$);

select public._probe_count('v_rebuilt_has_c', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T15 Charlie'
$sql$);

-- -- 8. Nothing a client can call answers 'has this person blocked me'

set local request.jwt.claims =
  '{"sub":"15a00001-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('a_blocks_table_closed', $sql$
  select count(*) from public.blocks
$sql$);

select public._probe('a_ever_blocked_not_callable', $sql$
  select private.ever_blocked_pair('15a00001-0000-0000-0000-000000000001', '15a00002-0000-0000-0000-000000000002')
$sql$);

select public._probe('a_blocked_pair_not_callable', $sql$
  select private.is_blocked_pair('15a00001-0000-0000-0000-000000000001', '15a00002-0000-0000-0000-000000000002')
$sql$);

reset role;
set local role anon;

select public._probe('anon_private_schema', $sql$
  select private.is_hidden_from_me('15a00002-0000-0000-0000-000000000002')
$sql$);



set local request.jwt.claims =
  '{"sub":"15b0000f-0000-0000-0000-00000000000f","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('unblock_non_member', $sql$
  select public.unblock_member((select f.v from public._fixture f where f.k = 'blk_ab')::uuid)
$sql$);

select public._probe('my_blocks_non_member', $sql$
  select 1 from public.my_blocks()
$sql$);

reset role;

select public._probe('insert_self_block', $sql$
  insert into public.blocks (blocker_id, blocked_id) values ('15a00001-0000-0000-0000-000000000001', '15a00001-0000-0000-0000-000000000001')
$sql$);

select public._probe('insert_duplicate_active', $sql$
  insert into public.blocks (blocker_id, blocked_id) values ('15a00001-0000-0000-0000-000000000001', '15a00002-0000-0000-0000-000000000002')
$sql$);

-- ---------------------------------------------------------------------------
-- Assertions
--
-- The last probe left a client role active, and _tap is a temp table that role
-- cannot write. The reset is what keeps the first INSERT below from dying with
-- 42501, which is how test 08 first failed.
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_pre_stack_has_b'),
  '1',
  'before a block, B is in A''s stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_pre_sees_b_photo'),
  'true',
  'before a block, A can see B''s photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_pre_stack_has_a'),
  '1',
  'before a block, A is in B''s stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c_pre_sees_b_photo'),
  'true',
  'a bystander can see B''s photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'block_bad_source'),
  '22023',
  'a source outside offer, connection and artist is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'block_invented_offer'),
  'P0050',
  'an offer id that belongs to nobody is not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'block_other_viewers_offer'),
  'P0050',
  'somebody else''s offer is the same not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'block_non_member'),
  'P0031',
  'a signed-in user with no profile cannot block'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_stack_no_b'),
  '0',
  'a block made AFTER the stack was cached removes the blocked person from it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_stack_keeps_c'),
  '1',
  'the same cached stack still shows everybody else'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_sees_b_photo'),
  'false',
  'the blocker cannot see the blocked person''s photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_artist_photo_path_b'),
  '1',
  'artist_photo_path is null for a blocked pair, because it asks can_view_photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_detail_b'),
  'P0047',
  'match_detail on a blocked person''s offer is not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_detail_c_control'),
  'ok',
  'match_detail still works for everybody else'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_decide_b'),
  'P0047',
  'decide_match on a blocked person''s offer is not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_blocks_list'),
  '1',
  'my_blocks lists the one active block A made'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_blocks_name'),
  'T15 Bravo',
  'my_blocks names the blocked person'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_stack_no_a'),
  '0',
  'the blocked person cannot see the blocker in their stack either'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_stack_keeps_c'),
  '1',
  'the blocked person''s stack still shows everybody else'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_sees_a_photo'),
  'false',
  'the blocked person cannot see the blocker''s photo, in the other direction'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_decide_a'),
  'P0047',
  'the blocked person cannot decide on the blocker''s offer'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_blocks_list_empty'),
  '0',
  'a block made OF somebody is never listed to them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c_sees_b_photo'),
  'true',
  'a bystander still sees B''s photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c_stack_has_both'),
  '2',
  'a bystander''s own stack shows both of them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'unblock_ab'),
  'ok',
  'the blocker can lift their own block'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_stack_still_no_b'),
  '0',
  'one side''s unblock leaves the pair hidden while the other block is active'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_sees_b_photo_still_hidden'),
  'false',
  'the photo stays hidden while the other block is active'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'unblock_not_mine'),
  'P0052',
  'somebody else''s block is not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'unblock_again'),
  'P0052',
  'a block that is already lifted is not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'unblock_ba'),
  'ok',
  'the second blocker lifts theirs'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'b_sees_a_photo_again'),
  'true',
  'with no active block left, the photo is visible again'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_stack_no_b_after_unblock'),
  '0',
  'with no active block left, the cached offer stays out: an ever-blocked pair never returns to the stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_sees_b_photo_again'),
  'true',
  'and A can see B''s photo again'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_pre_tracks'),
  '6',
  'before a block L sees all six of R''s tracks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_pre_artist_row'),
  '1',
  'and R''s artist row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_pre_saves'),
  '1',
  'and their own save'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_pre_queue_r'),
  '6',
  'and all six of R''s tracks reach the band, because L follows R'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l3_pre_tracks'),
  '6',
  'L3 sees six too, before R blocks them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ct_tracks'),
  '6',
  'a bystander sees all six'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ct_play_r'),
  'ok',
  'a bystander can play R''s track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ct_share_slug'),
  '1',
  'a bystander gets R''s share link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'block_self_artist'),
  'P0051',
  'an artist cannot block themselves'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_tracks'),
  '0',
  'after a block the artist''s tracks are gone for the blocker'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_artist_row'),
  '0',
  'and so is the artist row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_saves_filtered'),
  '0',
  'the save stays in the table but is not returned'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_queue_r'),
  '0',
  'none of the artist''s tracks reach the band'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_play_r'),
  'P0009',
  'a blocked artist''s track cannot be played'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_ambient_play_r'),
  'P0009',
  'or counted as an ambient play'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_tap_r'),
  'P0049',
  'or tapped'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_share_slug'),
  '1',
  'the artist''s share link is null'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_artist_photo'),
  '1',
  'and so is their photo path'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_follow_attempt'),
  '42501',
  'following a blocked artist is refused by the policy'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'r_own_tracks'),
  '6',
  'the artist still sees their own tracks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l3_tracks'),
  '0',
  'when an artist blocks a member the member loses the artist''s tracks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l3_queue_r'),
  '0',
  'and the band'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'r_sees_r2_tracks'),
  '0',
  'an artist cannot see the artist they blocked'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'r2_sees_r_tracks'),
  '0',
  'and the other artist cannot see them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'unblock_lr'),
  'ok',
  'L lifts the block on R'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_saves_back'),
  '1',
  'the save is returned again'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'l_tracks_back'),
  '6',
  'and so are the tracks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n1_conn_pre'),
  '1',
  'before a block N1 has N2 as a connection'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n1_sees_n2_matches_photo'),
  'true',
  'and can see N2''s matches-only photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n2_conn_pre'),
  '1',
  'N2 has N1 too'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n1_wrong_connection'),
  'P0050',
  'another person''s connection id is not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n1_conn_blocked'),
  '0',
  'a blocked connection leaves the blocker''s list'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n1_n2_matches_photo_blocked'),
  'false',
  'and the matches-only photo is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n2_conn_blocked'),
  '0',
  'it leaves the blocked person''s list too, so both handles are hidden'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n2_sees_n1_matches_photo_blocked'),
  'false',
  'and their view of N1''s photo is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n1_unblock'),
  'ok',
  'N1 lifts the block'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n1_conn_ever'),
  '0',
  'a pair that has ever had a block never reappears in connections'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n1_n2_matches_photo_ever'),
  'false',
  'and a matches-only photo stays hidden: the matched branch of can_view_photo agrees'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n1_sees_n2_everyone_photo'),
  'true',
  'while an everyone photo is visible again, because the active block is lifted'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'n2_conn_ever'),
  '0',
  'the other side stays severed too'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'x_unblock_y'),
  'ok',
  'X lifts the block'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'y_decide_after_ever'),
  'false|<null>',
  'Y''s hello is NOT mutual and returns no handle, because the pair has ever had a block'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'q_decide_control'),
  'true|+2348010000013',
  'the same hello with no block in the history IS mutual and returns the handle'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_pre_stack_has_v'),
  '1',
  'before the block, the artist is in U''s stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v_pre_stack_has_u'),
  '1',
  'and U is in the artist''s stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_unblocks_v'),
  'ok',
  'U lifts the block'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_cached_no_v'),
  '0',
  'after the unblock, the cached offer still hides the ever-blocked artist from U'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_cached_keeps_c'),
  '1',
  'while everybody else in the cached stack is still shown'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v_cached_no_u'),
  '0',
  'and the artist''s cached stack no longer shows U either'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_rebuilt_no_v'),
  '0',
  'a REBUILT stack excludes the ever-blocked artist too'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'u_rebuilt_has_c'),
  '1',
  'and the rebuild really happened: a bystander is in it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v_rebuilt_no_u'),
  '0',
  'the artist''s rebuilt stack excludes U'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v_rebuilt_has_c'),
  '1',
  'and it was rebuilt too'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_blocks_table_closed'),
  '42501',
  'a client cannot read the blocks table'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_ever_blocked_not_callable'),
  '42501',
  'the ever-blocked helper has no grant to authenticated'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_blocked_pair_not_callable'),
  '42501',
  'nor does the active-block helper'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_private_schema'),
  '42501',
  'anon cannot reach the private schema at all'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'unblock_non_member'),
  'P0031',
  'a non-member cannot unblock'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'my_blocks_non_member'),
  'P0031',
  'or list blocks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'insert_self_block'),
  '23514',
  'the table refuses a block of yourself'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'insert_duplicate_active'),
  '23505',
  'and a second ACTIVE block of the same pair'
);

insert into _tap (line)
select is(
  (select count(*)::int from public._fixture f where f.k in ('off_ab','off_ac','off_ba')),
  3,
  'the three cached offers the block cases need exist'
);

insert into _tap (line)
select is(
  (select f.v::int from public._fixture f where f.k = 'blk_ab_rows_after_repeat'),
  1,
  'two block calls leave one block row'
);

insert into _tap (line)
select is(
  (select (select f.v from public._fixture f where f.k = 'blk_ab') = (select r.outcome from public._role_probe r where r.case_name = 'block_ab')),
  true,
  'the id the first call returned is the row that exists'
);

insert into _tap (line)
select is(
  (select (select f.v from public._fixture f where f.k = 'blk_ab') = (select r.outcome from public._role_probe r where r.case_name = 'block_ab_again')),
  true,
  'the repeat returned the same id'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.match_decisions md where md.viewer_id = '15a00001-0000-0000-0000-000000000001' and md.candidate_id = '15a00002-0000-0000-0000-000000000002'),
  0,
  'a refused decision wrote nothing'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.blocks b where (b.blocker_id = '15a00001-0000-0000-0000-000000000001' and b.blocked_id = '15a00002-0000-0000-0000-000000000002') or (b.blocker_id = '15a00002-0000-0000-0000-000000000002' and b.blocked_id = '15a00001-0000-0000-0000-000000000001')),
  3,
  'three blocks between them, none deleted: blocks are history'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.blocks b where ((b.blocker_id = '15a00001-0000-0000-0000-000000000001' and b.blocked_id = '15a00002-0000-0000-0000-000000000002') or (b.blocker_id = '15a00002-0000-0000-0000-000000000002' and b.blocked_id = '15a00001-0000-0000-0000-000000000001')) and b.unblocked_at is not null),
  2,
  'two of them carry an unblocked_at'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.blocks b where b.blocker_id = '15a00001-0000-0000-0000-000000000001' and b.blocked_id = '15a00002-0000-0000-0000-000000000002' and b.unblocked_at is null),
  1,
  'a re-block is a new active row'
);

insert into _tap (line)
select is(
  (select (select r.outcome from public._role_probe r where r.case_name = 'reblock_ab') <> (select f.v from public._fixture f where f.k = 'blk_ab')),
  true,
  'the re-block has its own id'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.artist_follows af where af.user_id = '15a00005-0000-0000-0000-000000000005' and af.artist_id = '15a00004-0000-0000-0000-000000000004'),
  0,
  'blocking an artist deleted the follow'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.saved_tracks s where s.user_id = '15a00005-0000-0000-0000-000000000005'),
  1,
  'and left the save in place'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.artist_follows af where (af.user_id = '15a00004-0000-0000-0000-000000000004' and af.artist_id = '15a00008-0000-0000-0000-000000000008') or (af.user_id = '15a00008-0000-0000-0000-000000000008' and af.artist_id = '15a00004-0000-0000-0000-000000000004')),
  0,
  'two artists who followed each other have both follows deleted'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.artist_follows af where af.user_id = '15a00005-0000-0000-0000-000000000005' and af.artist_id = '15a00004-0000-0000-0000-000000000004'),
  0,
  'an unblock does not bring the follow back'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.match_decisions md where md.viewer_id = '15a0000c-0000-0000-0000-00000000000c' and md.candidate_id = '15a0000b-0000-0000-0000-00000000000b' and md.decision = 'hi'),
  1,
  'the hello was recorded, silently, even though it could not become a match'
);

insert into _tap (line)
select is(
  (select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('is_hidden_from_me', 'is_blocked_pair', 'ever_blocked_pair', 'track_hidden_from_me')),
  0,
  'none of the four helpers exists in the public schema, which is an endpoint'
);

insert into _tap (line)
select is(
  (select count(*)::int from pg_proc p where p.pronamespace = 'private'::regnamespace and p.proname in ('is_hidden_from_me', 'is_blocked_pair', 'ever_blocked_pair', 'track_hidden_from_me')),
  4,
  'all four exist in private'
);

insert into _tap (line)
select is(
  (select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'block_artist'),
  true,
  'L blocking the artist returned a block id'
);

insert into _tap (line)
select is(
  (select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'block_ba'),
  true,
  'B blocking A returned a block id'
);

insert into _tap (line)
select is(
  (select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'n1_block_n2'),
  true,
  'N1 blocking N2 from a connection returned a block id'
);

insert into _tap (line)
select is(
  (select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'r_blocks_l3'),
  true,
  'an artist blocking a listener from an offer returned a block id'
);

insert into _tap (line)
select is(
  (select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'r_blocks_r2'),
  true,
  'an artist blocking another artist returned a block id'
);

insert into _tap (line)
select is(
  (select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'x_block_y'),
  true,
  'X blocking Y from an offer returned a block id'
);

insert into _tap (line)
select is(
  (select r.outcome ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' from public._role_probe r where r.case_name = 'u_blocks_v'),
  true,
  'a member blocking an artist from the artist page returned a block id'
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
