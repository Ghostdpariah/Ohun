-- pgTAP: M3b saves and follows.
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: fixtures, probe table, temp table and all. Nothing is
-- kept. That RAISE is also how the results reach you: the Supabase SQL Editor
-- shows only the last statement's result, so every assertion appends a line to
-- a temp table and the exception message carries the whole transcript.
--
-- The results appear as the text of a red error. Read it line by line; any
-- line starting "not ok" is a failure, and the line after it says which case.
--
-- MUST run inside a transaction, because it uses SET LOCAL ROLE. Running it
-- outside one silently loses the role switch and every assertion below would
-- pass for the wrong reason.
--
-- What this file proves:
--
--   * a member can save a published track and cannot save a removed one;
--   * a client cannot name user_id on insert — the grant is track_id (or
--     artist_id) only, so the row always belongs to the caller;
--   * one member cannot read or delete another member's rows;
--   * the 500-save and 200-follow limits refuse the row after the ceiling.
--
-- Fixtures: 500 and 200 are the real numbers from 0011, so exercising them
-- needs real rows. The 501 filler tracks are bulk-inserted with the
-- published-track limit trigger disabled for the duration of the fixture —
-- 501 tracks for one artist is not what this file is about. It is re-enabled
-- before any assertion runs, so nothing below is tested against a modified
-- table.
--
-- Deletes are asserted by counting the row afterwards, as the owner, and NOT
-- by what DELETE returned. A DELETE that RLS filters to nothing still succeeds
-- with "0 rows affected", which is not an error and therefore proves nothing
-- on its own. The counts are taken during setup, because every assertion runs
-- at the end — a count taken there would describe the final state, not the
-- state each step left behind.

create extension if not exists pgtap with schema extensions;

-- Collects the TAP lines. The editor shows only the last statement, so each
-- assertion appends here and the final RAISE reads the whole table back.
create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(16);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   S  member, not an artist   — the caller under test
--   T  member, not an artist   — the other member, to prove isolation
--   A  artist                  — owns every track below
--   5d5d… 201 filler artists   — needed to reach the 200-follow limit
-- ---------------------------------------------------------------------------
delete from auth.users
 where id in (
   '5a5a1111-0000-0000-0000-000000000001',
   '5b5b2222-0000-0000-0000-000000000002',
   '5c5c3333-0000-0000-0000-000000000003'
 )
    or id::text like '5d5d0000-%';

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   '5a5a1111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 'saver.s@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '5b5b2222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 'other.t@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '5c5c3333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'artist.a@example.edu', '',
   now(), now(), now());

insert into public.profiles (id, display_name)
values
  ('5a5a1111-0000-0000-0000-000000000001', 'Saver S'),
  ('5b5b2222-0000-0000-0000-000000000002', 'Other T'),
  ('5c5c3333-0000-0000-0000-000000000003', 'Artist A')
on conflict (id) do nothing;

insert into public.artists (id, artist_name)
values ('5c5c3333-0000-0000-0000-000000000003', 'Artist A');

-- 201 filler artists. Their ids encode the number, so the follow-limit case
-- can select exactly the first 200 without depending on name ordering.
insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
select
  '00000000-0000-0000-0000-000000000000',
  ('5d5d0000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid,
  'authenticated', 'authenticated',
  'filler.' || n || '@example.edu', '',
  now(), now(), now()
from generate_series(1, 201) as n;

insert into public.profiles (id, display_name)
select
  ('5d5d0000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid,
  'Filler ' || n
from generate_series(1, 201) as n
on conflict (id) do nothing;

insert into public.artists (id, artist_name)
select
  ('5d5d0000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid,
  'Filler Artist ' || n
from generate_series(1, 201) as n;

-- 501 published tracks for A, plus one removed one.
alter table public.tracks disable trigger tracks_published_limit_trg;

insert into public.tracks (
  artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status
)
select
  '5c5c3333-0000-0000-0000-000000000003',
  'Filler ' || n,
  'Afrobeats',
  '5c5c3333-0000-0000-0000-000000000003/' || gen_random_uuid() || '.mp3',
  1024,
  now(),
  'published'
from generate_series(1, 501) as n;

-- The removed track gets an explicit id so the test below can name it. A
-- subquery would not do: a removed track is invisible to anyone but its own
-- artist, so `select id ... where status = 'removed'` returns nothing for S
-- and the INSERT would quietly write zero rows and report success.
insert into public.tracks (
  id, artist_id, title, genre, audio_path, size_bytes,
  rights_confirmed_at, status
)
values (
  '5c5c3333-0000-0000-0000-00000000dead',
  '5c5c3333-0000-0000-0000-000000000003',
  'Taken down',
  'Gospel',
  '5c5c3333-0000-0000-0000-000000000003/' || gen_random_uuid() || '.mp3',
  1024,
  now(),
  'removed'
);

alter table public.tracks enable trigger tracks_published_limit_trg;

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 03 and 04.
-- ---------------------------------------------------------------------------
drop table if exists public._role_probe;

create table public._role_probe (
  case_name text primary key,
  outcome text not null,
  -- The message behind the SQLSTATE. Never asserted on: `outcome` is what the
  -- tests compare, and it stays exactly 'ok' or the five-character SQLSTATE.
  -- Recorded so a refused case can be read without guessing which check inside
  -- the policy or trigger fired.
  detail text
);

-- update is required by ON CONFLICT DO UPDATE below. Without it the upsert
-- would raise 42501 from inside the handler, which is the one place a handler
-- cannot protect itself.
grant insert, update, select on public._role_probe to anon, authenticated;

-- Records one probe's outcome, and never raises.
--
-- Two guarantees, because a PL/pgSQL exception handler only protects the block
-- it belongs to:
--
--   * the EXECUTE sits inside the block, so a refusal — a policy denying an
--     INSERT, a trigger raising P0011 — becomes data instead of aborting the
--     script;
--   * the recording upserts. An exception raised INSIDE an exception handler is
--     not caught by that same handler, so a bare INSERT here would be the one
--     line able to take the whole file down: a repeated case name would raise
--     23505 from the handler and escape. ON CONFLICT removes that possibility.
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
    values (p_case, 'ok', null)
    on conflict (case_name) do update
      set outcome = excluded.outcome,
          detail  = excluded.detail;
  exception
    -- ASSERT_FAILURE is not covered by OTHERS: OTHERS deliberately excludes it
    -- and QUERY_CANCELED. P0004 is ASSERT_FAILURE's SQLSTATE, and the product
    -- raises P0004 for a deliberate refusal, so without this branch the
    -- refusal would escape the handler and abort the script instead of being
    -- recorded. The body is identical to the one below on purpose.
    when assert_failure then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate, sqlerrm)
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate, sqlerrm)
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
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
    values (p_case, v_count::text, null)
    on conflict (case_name) do update
      set outcome = excluded.outcome,
          detail  = excluded.detail;
  exception
    -- ASSERT_FAILURE is not covered by OTHERS: OTHERS deliberately excludes it
    -- and QUERY_CANCELED. P0004 is ASSERT_FAILURE's SQLSTATE, and the product
    -- raises P0004 for a deliberate refusal, so without this branch the
    -- refusal would escape the handler and abort the script instead of being
    -- recorded. The body is identical to the one below on purpose.
    when assert_failure then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate, sqlerrm)
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (p_case, sqlstate, sqlerrm)
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
  end;
end;
$$;

grant execute on function public._probe(text, text) to anon, authenticated;
grant execute on function public._probe_count(text, text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1. S saves a published track, and is refused a removed one
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"5a5a1111-0000-0000-0000-000000000001","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'save_published',
  $sql$
    insert into public.saved_tracks (track_id)
    select t.id
      from public.tracks t
     where t.artist_id = '5c5c3333-0000-0000-0000-000000000003'
       and t.title = 'Filler 1'
  $sql$
);

-- The policy's exists() requires status = 'published'; a removed track fails
-- the WITH CHECK, which surfaces as insufficient_privilege.
--
-- Named by id rather than looked up: S cannot see a removed track, so the FK
-- is satisfied by the row existing while the policy still refuses it. That is
-- exactly the case worth testing — a client naming a track it cannot see.
select public._probe(
  'save_removed',
  $sql$
    insert into public.saved_tracks (track_id)
    values ('5c5c3333-0000-0000-0000-00000000dead')
  $sql$
);

-- The column grant covers track_id only. Naming user_id is refused before the
-- policy is consulted, so a client cannot save on someone else's behalf.
select public._probe(
  'save_for_someone_else',
  $sql$
    insert into public.saved_tracks (user_id, track_id)
    select '5b5b2222-0000-0000-0000-000000000002', t.id
      from public.tracks t
     where t.artist_id = '5c5c3333-0000-0000-0000-000000000003'
       and t.title = 'Filler 2'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 2. T cannot see or delete S's save
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"5b5b2222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count(
  't_reads_s_saves',
  $sql$
    select 1
      from public.saved_tracks
     where user_id = '5a5a1111-0000-0000-0000-000000000001'
  $sql$
);

-- Allowed to run, filtered to nothing by the USING clause.
select public._probe(
  't_deletes_s_save',
  $sql$
    delete from public.saved_tracks
     where track_id = (
       select t.id from public.tracks t where t.title = 'Filler 1'
     )
  $sql$
);

-- Counted as the owner, because T cannot see the row either way and a count
-- taken as T would be 0 for the wrong reason.
reset role;

select public._probe_count(
  's_save_survives_t',
  $sql$
    select 1
      from public.saved_tracks
     where user_id = '5a5a1111-0000-0000-0000-000000000001'
       and track_id = (
         select t.id from public.tracks t where t.title = 'Filler 1'
       )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 3. S unsaves their own row
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"5a5a1111-0000-0000-0000-000000000001","role":"authenticated"}';

set local role authenticated;

select public._probe(
  's_unsaves_own',
  $sql$
    delete from public.saved_tracks
     where track_id = (
       select t.id from public.tracks t where t.title = 'Filler 1'
     )
  $sql$
);

reset role;

select public._probe_count(
  's_save_gone',
  $sql$
    select 1
      from public.saved_tracks
     where user_id = '5a5a1111-0000-0000-0000-000000000001'
       and track_id = (
         select t.id from public.tracks t where t.title = 'Filler 1'
       )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 4. The 500-save limit
--
-- 500 rows in one statement always land: the trigger's count can only see
-- rows already inserted, so the 500th row sees 499. The 501st is a separate
-- statement and sees 500.
-- ---------------------------------------------------------------------------
set local role authenticated;

select public._probe(
  'bulk_save_500',
  $sql$
    insert into public.saved_tracks (track_id)
    select t.id
      from public.tracks t
     where t.artist_id = '5c5c3333-0000-0000-0000-000000000003'
       and t.status = 'published'
       and t.title <> 'Filler 501'
     limit 500
  $sql$
);

select public._probe(
  'save_501',
  $sql$
    insert into public.saved_tracks (track_id)
    select t.id
      from public.tracks t
     where t.artist_id = '5c5c3333-0000-0000-0000-000000000003'
       and t.title = 'Filler 501'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 5. Follows
-- ---------------------------------------------------------------------------
select public._probe(
  's_follows_a',
  $sql$
    insert into public.artist_follows (artist_id)
    values ('5c5c3333-0000-0000-0000-000000000003')
  $sql$
);

-- T cannot read or delete S's follow.
set local request.jwt.claims =
  '{"sub":"5b5b2222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count(
  't_reads_s_follows',
  $sql$
    select 1
      from public.artist_follows
     where user_id = '5a5a1111-0000-0000-0000-000000000001'
  $sql$
);

select public._probe(
  't_deletes_s_follow',
  $sql$
    delete from public.artist_follows
     where artist_id = '5c5c3333-0000-0000-0000-000000000003'
  $sql$
);

reset role;

select public._probe_count(
  's_follow_survives_t',
  $sql$
    select 1
      from public.artist_follows
     where user_id = '5a5a1111-0000-0000-0000-000000000001'
       and artist_id = '5c5c3333-0000-0000-0000-000000000003'
  $sql$
);

-- A cannot follow themselves. Refused by the check constraint or by the
-- policy's user_id <> artist_id, whichever the executor reaches first.
set local request.jwt.claims =
  '{"sub":"5c5c3333-0000-0000-0000-000000000003","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'a_follows_self',
  $sql$
    insert into public.artist_follows (artist_id)
    values ('5c5c3333-0000-0000-0000-000000000003')
  $sql$
);

-- ---------------------------------------------------------------------------
-- 6. The 200-follow limit
--
-- S's single follow is cleared first so the count starts from zero; otherwise
-- the fillers would begin one row from the ceiling.
-- ---------------------------------------------------------------------------
reset role;

delete from public.artist_follows
 where user_id = '5a5a1111-0000-0000-0000-000000000001';

set local request.jwt.claims =
  '{"sub":"5a5a1111-0000-0000-0000-000000000001","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'bulk_follow_200',
  $sql$
    insert into public.artist_follows (artist_id)
    select ('5d5d0000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid
      from generate_series(1, 200) as n
  $sql$
);

select public._probe(
  'follow_201',
  $sql$
    insert into public.artist_follows (artist_id)
    values (('5d5d0000-0000-0000-0000-' || lpad('201', 12, '0'))::uuid)
  $sql$
);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'save_published'),
  'ok',
  'a member can save a published track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'save_removed'),
  '42501',
  'a member cannot save a track that is not published'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'save_for_someone_else'),
  '42501',
  'a client cannot name user_id on insert — the grant is track_id only'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 't_reads_s_saves'),
  '0',
  'a member cannot read another member''s saves'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_save_survives_t'),
  '1',
  'a member cannot delete another member''s save'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_save_gone'),
  '0',
  'a member can unsave their own track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bulk_save_500'),
  'ok',
  'exactly 500 saves are accepted'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'save_501'),
  'P0011',
  'the 501st save is refused'
);

insert into _tap (line)
select is(
  (select count(*)::text
     from public.saved_tracks
    where user_id = '5a5a1111-0000-0000-0000-000000000001'),
  '500',
  'exactly 500 saves exist after the refused 501st'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_follows_a'),
  'ok',
  'a member can follow an artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 't_reads_s_follows'),
  '0',
  'a member cannot read another member''s follows'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 's_follow_survives_t'),
  '1',
  'a member cannot delete another member''s follow'
);

insert into _tap (line)
select ok(
  (select outcome from public._role_probe where case_name = 'a_follows_self')
    in ('42501', '23514'),
  'an artist cannot follow themselves'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bulk_follow_200'),
  'ok',
  'exactly 200 follows are accepted'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'follow_201'),
  'P0012',
  'the 201st follow is refused'
);

insert into _tap (line)
select is(
  (select count(*)::text
     from public.artist_follows
    where user_id = '5a5a1111-0000-0000-0000-000000000001'),
  '200',
  'exactly 200 follows exist after the refused 201st'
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
