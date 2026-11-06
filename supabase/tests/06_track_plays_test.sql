-- pgTAP: M3b play telemetry.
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
--   * record_play() counts a play for a member on a published track;
--   * a second play inside 30 minutes is ignored, and one after it is not;
--   * a removed track cannot be counted, and a caller without a profile is
--     refused;
--   * no client can read or write track_plays directly, and anon cannot call
--     record_play();
--   * my_track_stats() returns the caller's own tracks only, one row each,
--     zeros included, with both plays and saves;
--   * my_follower_count() counts only the caller's followers.
--
-- The 30-minute window is tested by moving the existing row backwards rather
-- than by waiting. That is the only way to test it inside one transaction, and
-- it exercises exactly the same comparison the function makes.

create extension if not exists pgtap with schema extensions;

-- Collects the TAP lines. The editor shows only the last statement, so each
-- assertion appends here and the final RAISE reads the whole table back.
create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(15);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   A  artist   — two published tracks, one removed
--   B  artist   — one published track, to prove A cannot see its counts
--   M  member   — not an artist; the listener
--   X  signed in, no profile
-- ---------------------------------------------------------------------------
delete from auth.users
 where id in (
   '6a6a1111-0000-0000-0000-000000000001',
   '6b6b2222-0000-0000-0000-000000000002',
   '6c6c3333-0000-0000-0000-000000000003',
   '6d6d4444-0000-0000-0000-000000000004'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   '6a6a1111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 'artist.a@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '6b6b2222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 'artist.b@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '6c6c3333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'listener.m@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '6d6d4444-0000-0000-0000-000000000004',
   'authenticated', 'authenticated', 'outsider.x@example.edu', '',
   now(), now(), now());

-- X is deliberately absent here: the outsider has a session and no profile.
-- on conflict covers a project that runs Supabase's handle_new_user trigger,
-- which would have created these rows already.
insert into public.profiles (id, display_name)
values
  ('6a6a1111-0000-0000-0000-000000000001', 'Artist A'),
  ('6b6b2222-0000-0000-0000-000000000002', 'Artist B'),
  ('6c6c3333-0000-0000-0000-000000000003', 'Listener M')
on conflict (id) do nothing;

insert into public.artists (id, artist_name)
values
  ('6a6a1111-0000-0000-0000-000000000001', 'Artist A'),
  ('6b6b2222-0000-0000-0000-000000000002', 'Artist B');

insert into public.tracks (
  artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status
)
values
  ('6a6a1111-0000-0000-0000-000000000001',
   'Playable One', 'Hip-hop',
   '6a6a1111-0000-0000-0000-000000000001/' || gen_random_uuid() || '.mp3',
   1024, now(), 'published'),
  ('6a6a1111-0000-0000-0000-000000000001',
   'Playable Two', 'Gospel',
   '6a6a1111-0000-0000-0000-000000000001/' || gen_random_uuid() || '.mp3',
   1024, now(), 'published'),
  ('6b6b2222-0000-0000-0000-000000000002',
   'Someone Elses', 'Afrobeats',
   '6b6b2222-0000-0000-0000-000000000002/' || gen_random_uuid() || '.mp3',
   1024, now(), 'published');

-- The removed track gets an explicit id so record_play() can be handed a real,
-- existing, unpublished track. A subquery would return nothing: a removed
-- track is invisible to anyone but its own artist, and passing NULL would
-- exercise the null check instead of the published check.
insert into public.tracks (
  id, artist_id, title, genre, audio_path, size_bytes,
  rights_confirmed_at, status
)
values (
  '6a6a1111-0000-0000-0000-00000000dead',
  '6a6a1111-0000-0000-0000-000000000001',
  'Removed One', 'R&B',
  '6a6a1111-0000-0000-0000-000000000001/' || gen_random_uuid() || '.mp3',
  1024, now(), 'removed'
);

-- M follows A, so my_follower_count() has something to count.
insert into public.artist_follows (user_id, artist_id)
values (
  '6c6c3333-0000-0000-0000-000000000003',
  '6a6a1111-0000-0000-0000-000000000001'
);

-- M saves A's first track, so my_track_stats() reports a non-zero save count.
insert into public.saved_tracks (user_id, track_id)
select
  '6c6c3333-0000-0000-0000-000000000003',
  t.id
from public.tracks t
where t.title = 'Playable One';

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 03, 04 and 05.
-- ---------------------------------------------------------------------------
drop table if exists public._role_probe;

create table public._role_probe (
  case_name text primary key,
  outcome text not null,
  -- The message behind the SQLSTATE. Never asserted on: `outcome` is what the
  -- tests compare, and it stays exactly 'ok' or the five-character SQLSTATE.
  -- Recorded so a refused case can be read without guessing which check inside
  -- record_play() fired.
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
--   * the EXECUTE sits inside the block, so a refusal — record_play raising
--     P0009, a policy denying a SELECT — becomes data instead of aborting the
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
-- 1. A member records a play on a published track
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"6c6c3333-0000-0000-0000-000000000003","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'record_play',
  $sql$
    select public.record_play(
      (select t.id from public.tracks t where t.title = 'Playable One')
    )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 2. A second play inside 30 minutes is ignored
-- ---------------------------------------------------------------------------
select public._probe(
  'record_play_again',
  $sql$
    select public.record_play(
      (select t.id from public.tracks t where t.title = 'Playable One')
    )
  $sql$
);

reset role;

select public._probe_count(
  'rows_after_duplicate',
  $sql$
    select 1
      from public.track_plays
     where user_id = '6c6c3333-0000-0000-0000-000000000003'
       and track_id = (
         select t.id from public.tracks t where t.title = 'Playable One'
       )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 3. A play after the window is counted
--
-- The existing row is moved 31 minutes into the past, so the next call is
-- outside the 30-minute window without the test having to wait.
-- ---------------------------------------------------------------------------
update public.track_plays
   set played_at = now() - interval '31 minutes'
 where user_id = '6c6c3333-0000-0000-0000-000000000003';

set local role authenticated;

select public._probe(
  'record_play_after_window',
  $sql$
    select public.record_play(
      (select t.id from public.tracks t where t.title = 'Playable One')
    )
  $sql$
);

reset role;

select public._probe_count(
  'rows_after_window',
  $sql$
    select 1
      from public.track_plays
     where user_id = '6c6c3333-0000-0000-0000-000000000003'
       and track_id = (
         select t.id from public.tracks t where t.title = 'Playable One'
       )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 4. A removed track cannot be counted
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"6c6c3333-0000-0000-0000-000000000003","role":"authenticated"}';

set local role authenticated;

-- Named by id: the track exists and belongs to A, but its status is 'removed'.
-- record_play() is SECURITY DEFINER, so its own status check sees the row even
-- though M cannot.
select public._probe(
  'record_removed_track',
  $sql$
    select public.record_play('6a6a1111-0000-0000-0000-00000000dead')
  $sql$
);

-- ---------------------------------------------------------------------------
-- 5. A session without a profile is refused
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"6d6d4444-0000-0000-0000-000000000004","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'record_without_profile',
  $sql$
    select public.record_play(
      (select t.id from public.tracks t where t.title = 'Playable Two')
    )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 6. No client can touch track_plays directly
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"6c6c3333-0000-0000-0000-000000000003","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'client_reads_plays',
  $sql$
    select 1 from public.track_plays limit 1
  $sql$
);

select public._probe(
  'client_writes_plays',
  $sql$
    insert into public.track_plays (user_id, track_id)
    select
      '6c6c3333-0000-0000-0000-000000000003',
      t.id
    from public.tracks t
    where t.title = 'Playable Two'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 7. anon cannot call record_play()
-- ---------------------------------------------------------------------------
reset role;
set local role anon;

select public._probe(
  'anon_record_play',
  $sql$
    select public.record_play(
      (select t.id from public.tracks t where t.title = 'Playable One')
    )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 8. my_track_stats(): own tracks only, zeros included
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"6a6a1111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count(
  'a_stats_rows',
  $sql$
    select 1 from public.my_track_stats()
  $sql$
);

select public._probe_count(
  'a_stats_playable_one',
  $sql$
    select 1
      from public.my_track_stats()
     where track_id = (
             select t.id from public.tracks t where t.title = 'Playable One'
           )
       and plays = 2
       and saves = 1
  $sql$
);

select public._probe_count(
  'a_stats_playable_two',
  $sql$
    select 1
      from public.my_track_stats()
     where track_id = (
             select t.id from public.tracks t where t.title = 'Playable Two'
           )
       and plays = 0
       and saves = 0
  $sql$
);

-- A member who is not an artist owns no tracks, so the function returns none.
set local request.jwt.claims =
  '{"sub":"6c6c3333-0000-0000-0000-000000000003","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count(
  'm_stats_rows',
  $sql$
    select 1 from public.my_track_stats()
  $sql$
);

-- ---------------------------------------------------------------------------
-- 9. my_follower_count(): the caller's followers only
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"6a6a1111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count(
  'a_follower_count',
  $sql$
    select 1 where public.my_follower_count() = 1
  $sql$
);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'record_play'),
  'ok',
  'a member can record a play on a published track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'record_play_again'),
  'ok',
  'a repeat call inside the window succeeds without error'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rows_after_duplicate'),
  '1',
  'the repeat call inside 30 minutes adds no row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'record_play_after_window'),
  'ok',
  'a call after the window is accepted'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rows_after_window'),
  '2',
  'a call after 30 minutes adds a second row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'record_removed_track'),
  'P0009',
  'a removed track cannot be counted'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'record_without_profile'),
  'P0002',
  'a session with no profile cannot record a play'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'client_reads_plays'),
  '42501',
  'a client cannot read track_plays'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'client_writes_plays'),
  '42501',
  'a client cannot insert into track_plays'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_record_play'),
  '42501',
  'anon cannot execute record_play'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_stats_rows'),
  '3',
  'my_track_stats returns one row per own track, removed ones included'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_stats_playable_one'),
  '1',
  'my_track_stats reports 2 plays and 1 save for the played track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_stats_playable_two'),
  '1',
  'my_track_stats returns a row with 0 plays and 0 saves rather than omitting it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_stats_rows'),
  '0',
  'my_track_stats returns nothing for a member who owns no tracks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_follower_count'),
  '1',
  'my_follower_count counts the caller''s followers'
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
