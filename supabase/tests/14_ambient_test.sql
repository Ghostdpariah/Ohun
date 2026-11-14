-- pgTAP: the ambient music band and match_detail (0028).
--
-- RUN THIS AFTER 0028. Against a database without it, every assertion fails
-- (42883 no such function, or 42703 no such column).
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: the fixture members, artists and tracks, their photos,
-- follows and pinned songs, the plays, taps, offers and decisions, the
-- referral links the 0016 triggers create, the probe tables and the temp
-- table. Nothing is kept. That RAISE is also how the results reach you: the
-- Supabase SQL Editor shows only the last statement's result, so every
-- assertion appends a line to a temp table and the exception message carries
-- the whole transcript.
--
-- Any line starting "not ok" is a failure, and the line after it says which.
--
-- MUST run inside a transaction. This file writes auth.users, public.profiles,
-- artists, tracks, track_plays, ambient_taps, match_offers and match_decisions,
-- and it calls record_play(), record_ambient_play() and log_ambient_tap(). Run
-- it without the leading `begin;` and all of that commits. It also uses SET
-- LOCAL ROLE, which outside a transaction is silently lost, so every assertion
-- would pass for the wrong reason.
--
-- ---------------------------------------------------------------------------
-- WHY EVERY FIXTURE IS NAMED T14, AND WHAT THAT BUYS
--
-- The dev database holds real members, artists and tracks, and the functions
-- under test read the WHOLE database: ambient_queue() draws on every published
-- track, list_links() on every link. So:
--
--   * Assertions that count rows filter to a fixture (a T14 artist, a fixture
--     track id, a fixture link id) and never count the table.
--   * The queue is the one place real data can reach the output, and the
--     fixtures are built so that cannot change any assertion: 21 published
--     tracks by five fixture artists mean the queue is always SAMPLED (never
--     "all of them"), and the viewer follows only fixture artists and picks no
--     genres, so exactly 10 of the 20 slots come from fixture taste whatever
--     else exists. What real data may do is fill the other 10 slots, which no
--     assertion depends on.
--
-- TWO TRAPS THIS FILE IS WRITTEN AROUND
--
-- 1. track_plays, ambient_taps, match_offers and match_decisions have NO
--    client grants. A probe running as `authenticated` that read one directly
--    would record 42501 from the select instead of the answer the case is
--    about (docs/SECURITY.md lesson 3). Every read of those tables here is made
--    as the OWNER, after `reset role`; the probes only call functions. The one
--    deliberate exception is the case that asserts the 42501 itself.
--
-- 2. profile_photos has no client grants either, so fixture photos are inserted
--    as the owner. `path` is GENERATED from user_id and id, so the ids are
--    explicit and the expected paths are built from them rather than read back.
--
-- ---------------------------------------------------------------------------
-- What this file does NOT test, and why
--
-- The 20-track cap's "all of them when fewer" branch. The fixtures guarantee
-- more than 20 eligible tracks, so that branch is unreachable by design here;
-- driving it would mean hiding every real track, which this file will not do.
--
-- That the queue's order is random. A shuffle cannot be asserted on without
-- either a seed or a statistical test, and either would test the test. What IS
-- asserted is every rule the order must obey: size, the taste half, own tracks
-- never, unpublished never, and no artist twice in a row.
--
-- That a tap is dropped at Lagos midnight. One transaction, so now() never
-- moves. The uniqueness is asserted, and that the stored day IS the Lagos date.
--
-- Two members calling record_play() at the same instant. A single session
-- cannot block against itself.
-- ---------------------------------------------------------------------------

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(48);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   Q   T14 Queue Viewer    follows A1 and A2, picks no genres, and is ALSO an
--                           artist with two tracks of their own (never queued)
--   A1  T14 Act One         6 published tracks + 1 removed; a photo set to
--                           everyone; has an artist link
--   A2  T14 Act Two         6 published tracks; no photo
--   A3, A4, A5              3 published tracks each: the rest of the pool
--   W   T14 Detail Viewer   genres Gospel and Highlife; follows A1 and A2;
--                           pins an itunes song and a hand-typed one
--   C1  T14 Cand One        genres Gospel and Alte; follows A1, A2 and A3; pins
--                           the same two songs; four photos: everyone, matches,
--                           everyone, hidden
--   C2  T14 Cand Two        a candidate W has already passed
--   X   T14 Other Viewer    owns an offer on C1 that W must not be able to use
--   M   T14 Link Owner      owns a member link; J1 and J2 joined through it
--   J1..J4                  joiners: J1 and J3 played ONLY ambient, J2 and J4
--                           played a feed track
--   MG  T14 Manager         is_manager, for list_links()
--
--   NM  signed in, NO profile -- every not_a_member refusal
--
-- Track ids are '14c' + the number in hex, so the ones the cases name are
-- readable: 14c00001 and 14c00002 are A1's first two, 14c00007 is A1's removed
-- one.
-- ---------------------------------------------------------------------------

-- referral_links.owner_id is ON DELETE SET NULL, not cascade, so the links the
-- 0016 triggers make for these fixtures would outlive the users. Deleted first
-- and by owner, which is the only thing that can.
delete from public.referral_links
 where owner_id in (
   '14a00001-0000-0000-0000-000000000001',
   '14a00002-0000-0000-0000-000000000002',
   '14a00003-0000-0000-0000-000000000003',
   '14a00004-0000-0000-0000-000000000004',
   '14a00005-0000-0000-0000-000000000005',
   '14a00006-0000-0000-0000-000000000006',
   '14a00007-0000-0000-0000-000000000007',
   '14a00008-0000-0000-0000-000000000008',
   '14a00009-0000-0000-0000-000000000009',
   '14a0000a-0000-0000-0000-00000000000a',
   '14a0000b-0000-0000-0000-00000000000b',
   '14a0000c-0000-0000-0000-00000000000c',
   '14a0000d-0000-0000-0000-00000000000d',
   '14a0000e-0000-0000-0000-00000000000e',
   '14a0000f-0000-0000-0000-00000000000f',
   '14a00010-0000-0000-0000-000000000010'
 );

delete from public.artists
 where id in (
   '14a00001-0000-0000-0000-000000000001',
   '14a00002-0000-0000-0000-000000000002',
   '14a00003-0000-0000-0000-000000000003',
   '14a00004-0000-0000-0000-000000000004',
   '14a00005-0000-0000-0000-000000000005',
   '14a00006-0000-0000-0000-000000000006'
 );

-- profiles cascade from auth.users (0001); artists, tracks, track_plays,
-- ambient_taps, match_offers, match_decisions, profile_photos, artist_follows
-- and pinned_songs all cascade from those, so deleting the users clears
-- everything else this file writes.
delete from auth.users
 where id in (
   '14a00001-0000-0000-0000-000000000001',
   '14a00002-0000-0000-0000-000000000002',
   '14a00003-0000-0000-0000-000000000003',
   '14a00004-0000-0000-0000-000000000004',
   '14a00005-0000-0000-0000-000000000005',
   '14a00006-0000-0000-0000-000000000006',
   '14a00007-0000-0000-0000-000000000007',
   '14a00008-0000-0000-0000-000000000008',
   '14a00009-0000-0000-0000-000000000009',
   '14a0000a-0000-0000-0000-00000000000a',
   '14a0000b-0000-0000-0000-00000000000b',
   '14a0000c-0000-0000-0000-00000000000c',
   '14a0000d-0000-0000-0000-00000000000d',
   '14a0000e-0000-0000-0000-00000000000e',
   '14a0000f-0000-0000-0000-00000000000f',
   '14a00010-0000-0000-0000-000000000010',
   '14b00011-0000-0000-0000-000000000011'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
select
  '00000000-0000-0000-0000-000000000000',
  u.id::uuid, 'authenticated', 'authenticated', u.email, '',
  now(), now(), now()
from (values
  ('14a00001-0000-0000-0000-000000000001', 't14.queue@example.edu'),
  ('14a00002-0000-0000-0000-000000000002', 't14.act1@example.edu'),
  ('14a00003-0000-0000-0000-000000000003', 't14.act2@example.edu'),
  ('14a00004-0000-0000-0000-000000000004', 't14.act3@example.edu'),
  ('14a00005-0000-0000-0000-000000000005', 't14.act4@example.edu'),
  ('14a00006-0000-0000-0000-000000000006', 't14.act5@example.edu'),
  ('14a00007-0000-0000-0000-000000000007', 't14.detail@example.edu'),
  ('14a00008-0000-0000-0000-000000000008', 't14.cand1@example.edu'),
  ('14a00009-0000-0000-0000-000000000009', 't14.cand2@example.edu'),
  ('14a0000a-0000-0000-0000-00000000000a', 't14.other@example.edu'),
  ('14a0000b-0000-0000-0000-00000000000b', 't14.owner@example.edu'),
  ('14a0000c-0000-0000-0000-00000000000c', 't14.join1@example.edu'),
  ('14a0000d-0000-0000-0000-00000000000d', 't14.join2@example.edu'),
  ('14a0000e-0000-0000-0000-00000000000e', 't14.join3@example.edu'),
  ('14a0000f-0000-0000-0000-00000000000f', 't14.join4@example.edu'),
  ('14a00010-0000-0000-0000-000000000010', 't14.manager@example.edu'),
  ('14b00011-0000-0000-0000-000000000011', 't14.nomember@example.edu')
) as u(id, email);

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager)
values
  ('14a00001-0000-0000-0000-000000000001', 'T14 Queue Viewer', true,
   '{}'::text[], '{}'::text[], false),
  ('14a00002-0000-0000-0000-000000000002', 'T14 Act One Owner', true,
   '{}'::text[], '{}'::text[], false),
  ('14a00003-0000-0000-0000-000000000003', 'T14 Act Two Owner', true,
   '{}'::text[], '{}'::text[], false),
  ('14a00004-0000-0000-0000-000000000004', 'T14 Act Three Owner', true,
   '{}'::text[], '{}'::text[], false),
  ('14a00005-0000-0000-0000-000000000005', 'T14 Act Four Owner', true,
   '{}'::text[], '{}'::text[], false),
  ('14a00006-0000-0000-0000-000000000006', 'T14 Act Five Owner', true,
   '{}'::text[], '{}'::text[], false),
  ('14a00007-0000-0000-0000-000000000007', 'T14 Detail Viewer', true,
   array['Gospel', 'Highlife']::text[], '{}'::text[], false),
  ('14a00008-0000-0000-0000-000000000008', 'T14 Cand One', true,
   array['Gospel', 'Alté']::text[], '{}'::text[], false),
  ('14a00009-0000-0000-0000-000000000009', 'T14 Cand Two', true,
   '{}'::text[], '{}'::text[], false),
  ('14a0000a-0000-0000-0000-00000000000a', 'T14 Other Viewer', true,
   '{}'::text[], '{}'::text[], false),
  ('14a0000b-0000-0000-0000-00000000000b', 'T14 Link Owner', true,
   '{}'::text[], '{}'::text[], false),
  ('14a0000c-0000-0000-0000-00000000000c', 'T14 Join One', true,
   '{}'::text[], '{}'::text[], false),
  ('14a0000d-0000-0000-0000-00000000000d', 'T14 Join Two', true,
   '{}'::text[], '{}'::text[], false),
  ('14a0000e-0000-0000-0000-00000000000e', 'T14 Join Three', true,
   '{}'::text[], '{}'::text[], false),
  ('14a0000f-0000-0000-0000-00000000000f', 'T14 Join Four', true,
   '{}'::text[], '{}'::text[], false),
  ('14a00010-0000-0000-0000-000000000010', 'T14 Manager', true,
   '{}'::text[], '{}'::text[], true);

-- Q is an artist too, so "never the viewer's own tracks" has something to
-- exclude. A3 to A5 are the rest of the pool.
insert into public.artists (id, artist_name)
values
  ('14a00001-0000-0000-0000-000000000001', 'T14 Viewer Act'),
  ('14a00002-0000-0000-0000-000000000002', 'T14 Act One'),
  ('14a00003-0000-0000-0000-000000000003', 'T14 Act Two'),
  ('14a00004-0000-0000-0000-000000000004', 'T14 Act Three'),
  ('14a00005-0000-0000-0000-000000000005', 'T14 Act Four'),
  ('14a00006-0000-0000-0000-000000000006', 'T14 Act Five');

-- 21 published tracks for the pool, 1 removed, 2 of the viewer's own. The
-- audio path must start with the artist's id and end in a 36 character uuid
-- (tracks_audio_path_shape, 0009).
insert into public.tracks
  (id, artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status)
select
  ('14c' || lpad(to_hex(g.n), 5, '0') || '-0000-0000-0000-'
         || lpad(to_hex(g.n), 12, '0'))::uuid,
  g.artist_id,
  'T14 Track ' || g.n,
  'Afrobeats',
  g.artist_id::text || '/' || gen_random_uuid()::text || '.mp3',
  1024,
  now(),
  g.status
from (
  select n, '14a00002-0000-0000-0000-000000000002'::uuid as artist_id,
         case when n = 7 then 'removed' else 'published' end as status
    from generate_series(1, 7) as n
  union all
  select n, '14a00003-0000-0000-0000-000000000003'::uuid, 'published'
    from generate_series(11, 16) as n
  union all
  select n, '14a00004-0000-0000-0000-000000000004'::uuid, 'published'
    from generate_series(21, 23) as n
  union all
  select n, '14a00005-0000-0000-0000-000000000005'::uuid, 'published'
    from generate_series(31, 33) as n
  union all
  select n, '14a00006-0000-0000-0000-000000000006'::uuid, 'published'
    from generate_series(41, 43) as n
  union all
  select n, '14a00001-0000-0000-0000-000000000001'::uuid, 'published'
    from generate_series(51, 52) as n
) g;

-- Q and W follow the first two acts. C1 follows three, so exactly A1 and A2
-- are shared with W. artist_follows_not_self (0011) would refuse an artist
-- following themselves, and nothing here tries.
insert into public.artist_follows (user_id, artist_id)
values
  ('14a00001-0000-0000-0000-000000000001', '14a00002-0000-0000-0000-000000000002'),
  ('14a00001-0000-0000-0000-000000000001', '14a00003-0000-0000-0000-000000000003'),
  ('14a00007-0000-0000-0000-000000000007', '14a00002-0000-0000-0000-000000000002'),
  ('14a00007-0000-0000-0000-000000000007', '14a00003-0000-0000-0000-000000000003'),
  ('14a00008-0000-0000-0000-000000000008', '14a00002-0000-0000-0000-000000000002'),
  ('14a00008-0000-0000-0000-000000000008', '14a00003-0000-0000-0000-000000000003'),
  ('14a00008-0000-0000-0000-000000000008', '14a00004-0000-0000-0000-000000000004');

-- W and C1 share one catalogue pin (same Apple id) and one hand-typed pin that
-- differs only in case: 'T14 Quiet Song' / 'T14 Band' against 'T14 QUIET SONG'
-- / 'T14 BAND'. C1 also has a pin W does not. pinned_songs_source_consistent
-- (0008) wants a numeric source_id for itunes and null for manual.
insert into public.pinned_songs
  (user_id, position, title, artist, source, source_id)
values
  ('14a00007-0000-0000-0000-000000000007', 1,
   'T14 Song One', 'T14 Singer', 'itunes', '1400000001'),
  ('14a00007-0000-0000-0000-000000000007', 2,
   'T14 Quiet Song', 'T14 Band', 'manual', null),
  ('14a00008-0000-0000-0000-000000000008', 1,
   'T14 Song One', 'T14 Singer', 'itunes', '1400000001'),
  ('14a00008-0000-0000-0000-000000000008', 2,
   'T14 QUIET SONG', 'T14 BAND', 'manual', null),
  ('14a00008-0000-0000-0000-000000000008', 3,
   'T14 Unshared', 'T14 Nobody', 'manual', null);

-- profile_photos has NO client grants (0022), so this runs as the owner. The
-- ids are explicit because `path` is generated from user_id and id.
insert into public.profile_photos (id, user_id, position, visibility)
values
  ('14f00001-0000-0000-0000-000000000001',
   '14a00008-0000-0000-0000-000000000008', 1, 'everyone'),
  ('14f00002-0000-0000-0000-000000000002',
   '14a00008-0000-0000-0000-000000000008', 2, 'matches'),
  ('14f00003-0000-0000-0000-000000000003',
   '14a00008-0000-0000-0000-000000000008', 3, 'everyone'),
  ('14f00004-0000-0000-0000-000000000004',
   '14a00008-0000-0000-0000-000000000008', 4, 'hidden'),
  ('14f00005-0000-0000-0000-000000000005',
   '14a00002-0000-0000-0000-000000000002', 1, 'everyone');

-- Offers are inserted directly. my_matches() would build them from the whole
-- database, which is exactly what this file keeps out of its assertions.
-- O1: W's offer on C1.  O2: W's offer on C2, already passed.  O3: X's offer on
-- C1, which W must not be able to read.
insert into public.match_offers
  (id, viewer_id, candidate_id, rank, score, reason)
values
  ('14d00001-0000-0000-0000-000000000001',
   '14a00007-0000-0000-0000-000000000007',
   '14a00008-0000-0000-0000-000000000008', 1, 5, 'T14 reason'),
  ('14d00002-0000-0000-0000-000000000002',
   '14a00007-0000-0000-0000-000000000007',
   '14a00009-0000-0000-0000-000000000009', 2, 4, 'T14 reason'),
  ('14d00003-0000-0000-0000-000000000003',
   '14a0000a-0000-0000-0000-00000000000a',
   '14a00008-0000-0000-0000-000000000008', 1, 5, 'T14 reason');

insert into public.match_decisions (viewer_id, candidate_id, decision)
values ('14a00007-0000-0000-0000-000000000007',
        '14a00009-0000-0000-0000-000000000009', 'pass');

-- The two referral links the "active" cases need. The 0016 triggers made them
-- when the profile and the artist row were inserted. J1 and J2 join through
-- M's member link; J3 and J4 through A1's artist link.
create table public._fixture (k text primary key, v text not null);

grant select on public._fixture to anon, authenticated;

insert into public._fixture (k, v)
select 'member_link', l.id::text
  from public.referral_links l
 where l.owner_id = '14a0000b-0000-0000-0000-00000000000b'
   and l.kind = 'member';

insert into public._fixture (k, v)
select 'artist_link', l.id::text
  from public.referral_links l
 where l.owner_id = '14a00002-0000-0000-0000-000000000002'
   and l.kind = 'artist';

update public.profiles
   set referred_by_link = (select f.v::uuid from public._fixture f where f.k = 'member_link')
 where id in ('14a0000c-0000-0000-0000-00000000000c',
              '14a0000d-0000-0000-0000-00000000000d');

update public.profiles
   set referred_by_link = (select f.v::uuid from public._fixture f where f.k = 'artist_link')
 where id in ('14a0000e-0000-0000-0000-00000000000e',
              '14a0000f-0000-0000-0000-00000000000f');

-- Played_at defaults to now(), which equals each joiner's created_at inside
-- this transaction, so every play is inside the first seven days. J1 and J3
-- played ambient ONLY, J2 and J4 a feed track: so a link that counts ambient
-- would report 2 active joiners, and one that does not reports 1.
--
-- They play TRACK 3, not track 1: the my_track_stats case reads track 1 as its
-- artist, and joiners' plays on it would be counted there too.
insert into public.track_plays (user_id, track_id, source)
values
  ('14a0000c-0000-0000-0000-00000000000c',
   '14c00003-0000-0000-0000-000000000003', 'ambient'),
  ('14a0000d-0000-0000-0000-00000000000d',
   '14c00003-0000-0000-0000-000000000003', 'feed'),
  ('14a0000e-0000-0000-0000-00000000000e',
   '14c00003-0000-0000-0000-000000000003', 'ambient'),
  ('14a0000f-0000-0000-0000-00000000000f',
   '14c00003-0000-0000-0000-000000000003', 'feed');

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04, 09, 11, 12 and 13.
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
    -- ASSERT_FAILURE is excluded from OTHERS. Nothing in 0028 raises P0004,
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

-- ---------------------------------------------------------------------------
-- 1. Plays: feed and ambient dedupe WITHIN their own source, and never
--    suppress each other. Caller: Q.
--
-- Track 1 goes ambient FIRST and feed second. That order is the one that
-- matters: with the old unscoped dedupe, the ambient row would have made the
-- feed call a silent no-op, and a deliberate play would have gone uncounted.
-- Track 2 goes the other way round, which the old dedupe also handled, so it
-- guards against over-correcting.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"14a00001-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('play_t1_ambient', $sql$
  select public.record_ambient_play('14c00001-0000-0000-0000-000000000001')
$sql$);

select public._probe('play_t1_feed', $sql$
  select public.record_play('14c00001-0000-0000-0000-000000000001')
$sql$);

select public._probe('play_t2_feed', $sql$
  select public.record_play('14c00002-0000-0000-0000-000000000002')
$sql$);

select public._probe('play_t2_ambient', $sql$
  select public.record_ambient_play('14c00002-0000-0000-0000-000000000002')
$sql$);

-- Repeats inside 30 minutes: each source ignores its own repeat.
select public._probe('play_t1_feed_again', $sql$
  select public.record_play('14c00001-0000-0000-0000-000000000001')
$sql$);

select public._probe('play_t1_ambient_again', $sql$
  select public.record_ambient_play('14c00001-0000-0000-0000-000000000001')
$sql$);

-- 14c00007 is A1's REMOVED track.
select public._probe('ambient_play_unpublished', $sql$
  select public.record_ambient_play('14c00007-0000-0000-0000-000000000007')
$sql$);

set local request.jwt.claims =
  '{"sub":"14b00011-0000-0000-0000-000000000011","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('ambient_play_non_member', $sql$
  select public.record_ambient_play('14c00001-0000-0000-0000-000000000001')
$sql$);

-- ---------------------------------------------------------------------------
-- 2. The "ambient" exclusion
--
-- A1 is the caller for my_track_stats() and my_artist_link(): track 1 has one
-- feed play and one ambient play from Q, so plays must read 1, not 2.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"14a00002-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('stats_exclude_ambient', $sql$
  select s.plays::text
    from public.my_track_stats() s
   where s.track_id = '14c00001-0000-0000-0000-000000000001'
$sql$);

select public._probe_value('artist_link_active', $sql$
  select l.joins::text || '|' || l.active_7d::text
    from public.my_artist_link() l
$sql$);

set local request.jwt.claims =
  '{"sub":"14a0000b-0000-0000-0000-00000000000b","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('member_link_active', $sql$
  select l.joins::text || '|' || l.active_7d::text
    from public.my_member_link() l
$sql$);

set local request.jwt.claims =
  '{"sub":"14a00010-0000-0000-0000-000000000010","role":"authenticated"}';

reset role;
set local role authenticated;

-- Selected by the fixture link's id, so no real link can be mistaken for it.
select public._probe_value('list_links_active', $sql$
  select l.joins::text || '|' || l.active_7d::text
    from public.list_links('member') l
   where l.id = (select f.v::uuid from public._fixture f where f.k = 'member_link')
$sql$);

-- The CHECK, reached as the owner: authenticated has no INSERT grant on
-- track_plays, so as that role this would stop at 42501 before the constraint.
reset role;

select public._probe('source_check', $sql$
  insert into public.track_plays (user_id, track_id, source)
  values ('14a0000c-0000-0000-0000-00000000000c',
          '14c00001-0000-0000-0000-000000000001', 'bogus')
$sql$);

-- ---------------------------------------------------------------------------
-- 3. Taps. Caller: Q.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"14a00001-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('tap_first', $sql$
  select public.log_ambient_tap('14c00001-0000-0000-0000-000000000001')
$sql$);

-- The same track the same Lagos day: no error, no second row.
select public._probe('tap_repeat', $sql$
  select public.log_ambient_tap('14c00001-0000-0000-0000-000000000001')
$sql$);

select public._probe('tap_second_track', $sql$
  select public.log_ambient_tap('14c00002-0000-0000-0000-000000000002')
$sql$);

select public._probe('tap_unknown_track', $sql$
  select public.log_ambient_tap('14cffff0-0000-0000-0000-0000000000ff')
$sql$);

select public._probe('tap_unpublished_track', $sql$
  select public.log_ambient_tap('14c00007-0000-0000-0000-000000000007')
$sql$);

-- A client cannot read the table at all. This is the one case that WANTS the
-- 42501 (trap 1 in the header).
select public._probe('tap_table_closed', $sql$
  select count(*) from public.ambient_taps
$sql$);

set local request.jwt.claims =
  '{"sub":"14b00011-0000-0000-0000-000000000011","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('tap_non_member', $sql$
  select public.log_ambient_tap('14c00001-0000-0000-0000-000000000001')
$sql$);

-- ---------------------------------------------------------------------------
-- 4. The queue. Caller: Q.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"14a00001-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('queue_size', $sql$
  select 1 from public.ambient_queue()
$sql$);

select public._probe_value('queue_positions', $sql$
  select min(q.queue_position)::text || '-' || max(q.queue_position)::text
    from public.ambient_queue() q
$sql$);

-- Exactly 10 slots come from the 12 tracks by the two followed artists, and
-- the random half may add the other two. So at least 10, whatever else exists.
select public._probe_count('queue_taste_half', $sql$
  select 1 from public.ambient_queue() q
   where q.artist_id in ('14a00002-0000-0000-0000-000000000002',
                         '14a00003-0000-0000-0000-000000000003')
$sql$);

-- Q's own tracks are 14c00033 and 14c00034 in hex, 51 and 52 in decimal.
select public._probe_count('queue_own_tracks', $sql$
  select 1 from public.ambient_queue() q
   where q.artist_id = '14a00001-0000-0000-0000-000000000001'
$sql$);

select public._probe_count('queue_unpublished', $sql$
  select 1 from public.ambient_queue() q
   where q.track_id = '14c00007-0000-0000-0000-000000000007'
$sql$);

-- The same rule three times, because each call is a fresh shuffle and a rule
-- that holds only most of the time is not a rule.
select public._probe_count('queue_no_repeat_1', $sql$
  select 1
    from (
      select q.artist_id,
             lag(q.artist_id) over (order by q.queue_position) as prev_artist
        from public.ambient_queue() q
    ) s
   where s.artist_id = s.prev_artist
$sql$);

select public._probe_count('queue_no_repeat_2', $sql$
  select 1
    from (
      select q.artist_id,
             lag(q.artist_id) over (order by q.queue_position) as prev_artist
        from public.ambient_queue() q
    ) s
   where s.artist_id = s.prev_artist
$sql$);

select public._probe_count('queue_no_repeat_3', $sql$
  select 1
    from (
      select q.artist_id,
             lag(q.artist_id) over (order by q.queue_position) as prev_artist
        from public.ambient_queue() q
    ) s
   where s.artist_id = s.prev_artist
$sql$);

-- audio_path is not a column of the result, so asking for it is 42703.
select public._probe('queue_no_audio_path', $sql$
  select q.audio_path from public.ambient_queue() q limit 1
$sql$);

set local request.jwt.claims =
  '{"sub":"14b00011-0000-0000-0000-000000000011","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('queue_non_member', $sql$
  select 1 from public.ambient_queue()
$sql$);

-- ---------------------------------------------------------------------------
-- 5. match_detail. Caller: W, whose offers are O1 (on C1) and O2 (on C2,
--    already passed).
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"14a00007-0000-0000-0000-000000000007","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('detail_photo_paths', $sql$
  select array_to_string(d.photo_paths, ',')
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

select public._probe_value('detail_photo_count', $sql$
  select cardinality(d.photo_paths)::text
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

select public._probe_value('detail_artists_count', $sql$
  select jsonb_array_length(d.shared_artists)::text
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

select public._probe_value('detail_artist1_name', $sql$
  select d.shared_artists -> 0 ->> 'name'
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

select public._probe_value('detail_artist1_photo', $sql$
  select d.shared_artists -> 0 ->> 'photo_path'
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

select public._probe_value('detail_artist2_photo_null', $sql$
  select jsonb_typeof(d.shared_artists -> 1 -> 'photo_path')
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

select public._probe_value('detail_songs_count', $sql$
  select jsonb_array_length(d.shared_songs)::text
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

select public._probe_value('detail_song1_source_id', $sql$
  select d.shared_songs -> 0 ->> 'source_id'
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

-- The CANDIDATE'S wording, not the viewer's.
select public._probe_value('detail_song2_title', $sql$
  select d.shared_songs -> 1 ->> 'title'
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

select public._probe_value('detail_song2_source_null', $sql$
  select jsonb_typeof(d.shared_songs -> 1 -> 'source_id')
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

select public._probe_value('detail_genres', $sql$
  select array_to_string(d.shared_genres, ',')
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

-- Everything EXCEPT the photo paths: the candidate's id must appear nowhere.
select public._probe_value('detail_no_candidate_id', $sql$
  select (
    (to_jsonb(d) - 'photo_paths')::text
      not like '%14a00008-0000-0000-0000-000000000008%'
  )::text
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

-- ...and INSIDE the photo paths it does, which is the leak docs/SECURITY.md
-- accepts. Asserted so that it is a recorded fact and not a surprise.
select public._probe_value('detail_paths_carry_id', $sql$
  select (
    select bool_and(p like '14a00008-0000-0000-0000-000000000008/%')
      from unnest(d.photo_paths) as p
  )::text
    from public.match_detail('14d00001-0000-0000-0000-000000000001') d
$sql$);

-- O3 is X's offer on C1.
select public._probe('detail_other_viewers_offer', $sql$
  select 1 from public.match_detail('14d00003-0000-0000-0000-000000000003')
$sql$);

select public._probe('detail_invented_offer', $sql$
  select 1 from public.match_detail('14dfffff-0000-0000-0000-0000000000ff')
$sql$);

-- O2 is W's offer on C2, whom W has already passed.
select public._probe('detail_decided_offer', $sql$
  select 1 from public.match_detail('14d00002-0000-0000-0000-000000000002')
$sql$);

set local request.jwt.claims =
  '{"sub":"14b00011-0000-0000-0000-000000000011","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('detail_non_member', $sql$
  select 1 from public.match_detail('14d00001-0000-0000-0000-000000000001')
$sql$);

-- ---------------------------------------------------------------------------
-- Assertions
--
-- Everything from here is read as the OWNER.
-- ---------------------------------------------------------------------------
reset role;

-- ---- the CHECK
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'source_check'),
  '23514',
  'track_plays refuses a source outside feed and ambient'
);

-- ---- feed and ambient dedupe within their own source and never suppress
insert into _tap (line)
select is(
  (select count(*)::int from public.track_plays
    where user_id = '14a00001-0000-0000-0000-000000000001'
      and track_id = '14c00001-0000-0000-0000-000000000001'
      and source = 'feed'),
  1,
  'an ambient play does NOT suppress a later deliberate play of the same track'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.track_plays
    where user_id = '14a00001-0000-0000-0000-000000000001'
      and track_id = '14c00001-0000-0000-0000-000000000001'
      and source = 'ambient'),
  1,
  'the ambient play of that track was still counted'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.track_plays
    where user_id = '14a00001-0000-0000-0000-000000000001'
      and track_id = '14c00002-0000-0000-0000-000000000002'
      and source = 'ambient'),
  1,
  'a deliberate play does NOT suppress a later ambient play of the same track'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.track_plays
    where user_id = '14a00001-0000-0000-0000-000000000001'
      and track_id = '14c00002-0000-0000-0000-000000000002'
      and source = 'feed'),
  1,
  'the deliberate play of that track was still counted'
);

-- The repeats were issued after the first plays, so a count of 1 means each
-- source dropped its own repeat. Counts are by source for the same pair.
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'play_t1_feed_again'),
  'ok',
  'a repeated feed play inside 30 minutes is ignored without an error'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'play_t1_ambient_again'),
  'ok',
  'a repeated ambient play inside 30 minutes is ignored without an error'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ambient_play_unpublished'),
  'P0009',
  'an ambient play of an unpublished track is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ambient_play_non_member'),
  'P0031',
  'a signed-in user with no profile cannot log an ambient play'
);

-- ---- the exclusion
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'stats_exclude_ambient'),
  '1',
  'my_track_stats counts the feed play and not the ambient one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'member_link_active'),
  '2|1',
  'a member link counts 2 joiners and 1 active: an ambient-only joiner is not active'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'artist_link_active'),
  '2|1',
  'an artist link counts 2 joiners and 1 active: an ambient-only joiner is not active'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'list_links_active'),
  '2|1',
  'list_links applies the same exclusion'
);

-- ---- taps
insert into _tap (line)
select is(
  (select count(*)::int from public.ambient_taps
    where user_id = '14a00001-0000-0000-0000-000000000001'
      and track_id = '14c00001-0000-0000-0000-000000000001'),
  1,
  'tapping the same track twice on the same Lagos day leaves one row'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.ambient_taps
    where user_id = '14a00001-0000-0000-0000-000000000001'),
  2,
  'a different track is a separate tap'
);

insert into _tap (line)
select is(
  (select count(*)::int from public.ambient_taps
    where user_id = '14a00001-0000-0000-0000-000000000001'
      and tap_day = (now() at time zone 'Africa/Lagos')::date),
  2,
  'the stored tap day is the Lagos date'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tap_repeat'),
  'ok',
  'a repeated tap raises nothing'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tap_unknown_track'),
  'P0049',
  'a tap on a track that does not exist raises P0049'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tap_unpublished_track'),
  'P0049',
  'a tap on an unpublished track raises P0049'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tap_non_member'),
  'P0031',
  'a signed-in user with no profile cannot log a tap'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tap_table_closed'),
  '42501',
  'a client cannot read ambient_taps at all'
);

-- ---- the queue
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_size'),
  '20',
  'the queue is 20 tracks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_positions'),
  '1-20',
  'queue positions run 1 to 20'
);

insert into _tap (line)
select ok(
  (select case when outcome ~ '^[0-9]+$' then outcome::int end
     from public._role_probe where case_name = 'queue_taste_half') >= 10,
  'at least 10 of the 20 come from artists the viewer follows'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_own_tracks'),
  '0',
  'the viewer''s own tracks are never queued'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_unpublished'),
  '0',
  'an unpublished track is never queued'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_no_repeat_1'),
  '0',
  'no artist twice in a row (run 1)'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_no_repeat_2'),
  '0',
  'no artist twice in a row (run 2)'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_no_repeat_3'),
  '0',
  'no artist twice in a row (run 3)'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_no_audio_path'),
  '42703',
  'the queue has no audio_path column to select'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'queue_non_member'),
  'P0031',
  'a signed-in user with no profile cannot ask for a queue'
);

-- ---- match_detail
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_photo_paths'),
  '14a00008-0000-0000-0000-000000000008/14f00001-0000-0000-0000-000000000001.webp,'
    || '14a00008-0000-0000-0000-000000000008/14f00003-0000-0000-0000-000000000003.webp',
  'photo paths are the Everyone photos in slot order'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_photo_count'),
  '2',
  'a matches-only photo and a hidden photo are not returned'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_artists_count'),
  '2',
  'two artists are followed by both people'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_artist1_name'),
  'T14 Act One',
  'shared artists are ordered by name'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_artist1_photo'),
  '14a00002-0000-0000-0000-000000000002/14f00005-0000-0000-0000-000000000005.webp',
  'a shared artist carries their visible slot 1 photo path'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_artist2_photo_null'),
  'null',
  'a shared artist with no visible photo has a null photo path'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_songs_count'),
  '2',
  'two pinned songs are shared, one by catalogue id and one by normalised text'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_song1_source_id'),
  '1400000001',
  'a catalogue song carries its source id'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_song2_title'),
  'T14 QUIET SONG',
  'a shared song is shown in the candidate''s own wording'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_song2_source_null'),
  'null',
  'a hand-typed song has a null source id'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_genres'),
  'Gospel',
  'only the genres both people picked are returned'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_no_candidate_id'),
  'true',
  'the candidate''s id appears nowhere in the output outside the photo paths'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_paths_carry_id'),
  'true',
  'the photo paths DO carry the candidate''s id, which is the accepted leak'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_other_viewers_offer'),
  'P0047',
  'somebody else''s offer is refused as not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_invented_offer'),
  'P0047',
  'an offer id that belongs to nobody gets the same answer'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_decided_offer'),
  'P0048',
  'an offer already decided is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'detail_non_member'),
  'P0031',
  'a signed-in user with no profile cannot ask for detail'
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
