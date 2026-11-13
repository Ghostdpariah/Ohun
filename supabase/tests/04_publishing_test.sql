-- pgTAP: M3a publishing rules.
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
-- What this file does NOT test: the storage.objects policies are exercised by
-- running the same USING expression they contain, because a real DELETE against
-- storage.objects would need a live storage service. The expression is copied
-- verbatim from 0010 so a change there has to be mirrored here — if they ever
-- drift, the test stops proving anything. That is noted at each case.

create extension if not exists pgtap with schema extensions;

-- Collects the TAP lines. The editor shows only the last statement, so each
-- assertion appends here and the final RAISE reads the whole table back.
create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(12);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   A  artist, member        (1 published track)
--   B  artist, member        (0 tracks)
--   M  member, NOT an artist
--   X  signed in, no profile
--
-- Tracks are inserted as the definer role so the fixtures do not depend on
-- publish_track() succeeding; the function is then tested against them.
-- ---------------------------------------------------------------------------
delete from public.tracks where artist_id in (
  'aaaa1111-0000-0000-0000-000000000001',
  'bbbb2222-0000-0000-0000-000000000002'
);

delete from public.artists where id in (
  'aaaa1111-0000-0000-0000-000000000001',
  'bbbb2222-0000-0000-0000-000000000002'
);

delete from auth.users where id in (
  'aaaa1111-0000-0000-0000-000000000001',
  'bbbb2222-0000-0000-0000-000000000002',
  'cccc3333-0000-0000-0000-000000000003',
  'dddd4444-0000-0000-0000-000000000004'
);

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   'aaaa1111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 'artist.a@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   'bbbb2222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 'artist.b@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   'cccc3333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'member.m@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   'dddd4444-0000-0000-0000-000000000004',
   'authenticated', 'authenticated', 'outsider.x@example.edu', '',
   now(), now(), now());

insert into public.profiles (id, display_name)
values
  ('aaaa1111-0000-0000-0000-000000000001', 'Artist A'),
  ('bbbb2222-0000-0000-0000-000000000002', 'Artist B'),
  ('cccc3333-0000-0000-0000-000000000003', 'Member M');

insert into public.artists (id, artist_name)
values
  ('aaaa1111-0000-0000-0000-000000000001', 'Artist A'),
  ('bbbb2222-0000-0000-0000-000000000002', 'Artist B');

-- One published track for A, so the "sixth track" case starts from 1 and the
-- delete-policy case has a live path to protect.
insert into public.tracks (
  artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status
)
values (
  'aaaa1111-0000-0000-0000-000000000001',
  'Existing track',
  'Hip-hop',
  'aaaa1111-0000-0000-0000-000000000001/'
    || '00000000-0000-0000-0000-0000000000a1.mp3',
  1024,
  now(),
  'published'
);

-- Four more for A: five published in total, which is the ceiling.
insert into public.tracks (
  artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status
)
select
  'aaaa1111-0000-0000-0000-000000000001',
  'Filler ' || n,
  'Afrobeats',
  'aaaa1111-0000-0000-0000-000000000001/'
    || '00000000-0000-0000-0000-0000000000b' || n || '.mp3',
  1024,
  now(),
  'published'
from generate_series(1, 4) as n;

-- The audio object a published track points at must exist for the policy test
-- to be meaningful. Inserted directly: this is a storage table, and the point
-- is the policy, not the upload path.
--
-- No DELETE first. Supabase blocks direct deletes on its storage tables, and
-- this transaction never commits, so there is nothing to clear — the insert is
-- the only statement needed. `on conflict do nothing` keeps it re-runnable if a
-- previous run somehow left the row behind. No conflict target is named: the
-- unique index belongs to storage, and naming it would tie this test to
-- Supabase's internal naming.
insert into storage.objects (bucket_id, name, owner_id, metadata)
values (
  'audio',
  'aaaa1111-0000-0000-0000-000000000001/'
    || '00000000-0000-0000-0000-0000000000a1.mp3',
  'aaaa1111-0000-0000-0000-000000000001',
  jsonb_build_object('size', 1024, 'mimetype', 'audio/mpeg')
)
on conflict do nothing;

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 03_rls_and_grants_test.sql.
-- ---------------------------------------------------------------------------
drop table if exists public._role_probe;

create table public._role_probe (
  case_name text primary key,
  outcome text not null,
  -- The SQLSTATE's message, plus the identity the probe ran as:
  --   'caller=<uuid|anon> msg=<sqlerrm>'
  -- Never asserted on: `outcome` is what the tests compare, and it stays
  -- exactly 'ok' or the five-character SQLSTATE. Recorded so a case that ran as
  -- the wrong user is visible in the report instead of having to be inferred
  -- from the outcome — claims are transaction-scoped, so a section that forgets
  -- to set them silently inherits the previous section's user.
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
--   * the EXECUTE sits inside the block, so a refusal — publish_track raising
--     P0004, a policy denying an INSERT — becomes data instead of aborting the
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
    values (
      p_case,
      'ok',
      'caller=' || coalesce((select auth.uid())::text, 'anon')
    )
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
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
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
    values (
      p_case,
      v_count::text,
      'caller=' || coalesce((select auth.uid())::text, 'anon')
    )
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
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
  end;
end;
$$;

grant execute on function public._probe(text, text) to anon, authenticated;
grant execute on function public._probe_count(text, text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1. A non-artist cannot publish
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"cccc3333-0000-0000-0000-000000000003","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'member_publish',
  $sql$
    select public.publish_track(
      'Nope', 'Hip-hop',
      'cccc3333-0000-0000-0000-000000000003/'
        || '00000000-0000-0000-0000-0000000000c1.mp3',
      null, null, true
    )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 2. A path in another artist's folder is rejected, even for an artist
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"bbbb2222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'foreign_folder',
  $sql$
    select public.publish_track(
      'Borrowed', 'Hip-hop',
      'aaaa1111-0000-0000-0000-000000000001/'
        || '00000000-0000-0000-0000-0000000000a1.mp3',
      null, null, true
    )
  $sql$
);

-- Also: the path check constraints, reached by a direct insert done as the
-- owner, must reject the same thing. This is the layer that would still hold
-- if publish_track() were ever bypassed.
--
-- reset role is load-bearing. `authenticated` has no INSERT grant on
-- public.tracks — 0009 revokes it and grants back only select and a
-- column-scoped update — so as that role the statement would stop at 42501
-- before any constraint was evaluated. The constraint is what this case is
-- about, not the privilege.
reset role;

select public._probe(
  'foreign_folder_constraint',
  $sql$
    insert into public.tracks (
      artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at
    ) values (
      'bbbb2222-0000-0000-0000-000000000002',
      'Borrowed', 'Hip-hop',
      'aaaa1111-0000-0000-0000-000000000001/'
        || '00000000-0000-0000-0000-0000000000a1.mp3',
      1024, now()
    )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 3. A sixth published track is accepted
--
-- This case is INVERTED from what it asserted before 0026, and kept rather
-- than deleted on purpose. The cap used to live in a trigger on public.tracks
-- (tracks_published_limit_trg -> enforce_published_track_limit), which raised
-- track_limit_reached / P0005 on the sixth. 0026 drops both.
--
-- A deleted case would prove nothing. This one still writes the sixth row and
-- now expects it to land, so the file fails if the trigger is ever restored —
-- which is the property worth testing once a rule is removed deliberately.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"aaaa1111-0000-0000-0000-000000000001","role":"authenticated"}';

-- Deliberately no `set local role authenticated` here. That role cannot insert
-- into public.tracks at all, so the statement would stop at 42501 and record a
-- privilege error instead of the answer this case is about. As the owner the
-- insert reaches the table's own rules — which, after 0026, no longer include
-- a count — and owner privileges are exactly what publish_track() runs with
-- internally, since it is SECURITY DEFINER.
reset role;

select public._probe(
  'sixth_track',
  $sql$
    insert into public.tracks (
      artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at
    ) values (
      'aaaa1111-0000-0000-0000-000000000001',
      'Sixth', 'Gospel',
      'aaaa1111-0000-0000-0000-000000000001/'
        || '00000000-0000-0000-0000-0000000000d1.mp3',
      1024, now()
    )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 4. remove_my_track cannot touch another artist's track
--
-- B must be the caller, and the claims have to be set HERE. They were left at
-- A by the previous section, and claims are transaction-scoped, so the old
-- "from the previous block's role switch" assumption ran this as A: the call
-- matched A's own row, removed it, and returned normally. That failed this
-- assertion and silently took one of the six published tracks that cases 7
-- and 12 count (five from the fixture, plus the sixth that section 3 now
-- publishes).
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"bbbb2222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

-- B aiming at A's row: the id exists, belongs to someone else.
select public._probe(
  'remove_other_artists_track',
  $sql$
    select public.remove_my_track(
      (select t.id
         from public.tracks t
        where t.artist_id = 'aaaa1111-0000-0000-0000-000000000001'
        limit 1)
    )
  $sql$
);

-- An id that belongs to nobody at all. Same outcome, which is the point: the
-- caller learns nothing about which ids exist.
select public._probe(
  'remove_nonexistent_track',
  $sql$
    select public.remove_my_track('00000000-0000-0000-0000-0000000000ff')
  $sql$
);

-- And A's track must still be published after B's attempt.
reset role;

select public._probe_count(
  'a_still_published',
  $sql$
    select 1
      from public.tracks
     where artist_id = 'aaaa1111-0000-0000-0000-000000000001'
       and status = 'published'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 5. An artist cannot delete the audio a published track uses
--
-- The USING expression below is copied verbatim from audio_delete_own in
-- 0010. If that policy changes, this must change with it.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"aaaa1111-0000-0000-0000-000000000001","role":"authenticated"}';

set local role authenticated;

select public._probe_count(
  'delete_published_audio',
  $sql$
    select 1
      from storage.objects
     where bucket_id = 'audio'
       and name = 'aaaa1111-0000-0000-0000-000000000001/'
              || '00000000-0000-0000-0000-0000000000a1.mp3'
       and public.is_artist()
       and (storage.foldername(name))[1] = (select auth.uid())::text
       and not exists (
         select 1
           from public.tracks t
          where t.audio_path = storage.objects.name
       )
  $sql$
);

-- The same expression must still admit an object no track references, or the
-- failed-publish cleanup could never run. The row tested here is an orphan:
-- its name appears in no tracks.audio_path, so `not exists` is true and the
-- row survives the filter.
reset role;

insert into storage.objects (bucket_id, name, owner_id, metadata)
values (
  'audio',
  'aaaa1111-0000-0000-0000-000000000001/'
    || '00000000-0000-0000-0000-0000000000e1.mp3',
  'aaaa1111-0000-0000-0000-000000000001',
  jsonb_build_object('size', 512, 'mimetype', 'audio/mpeg')
)
on conflict do nothing;

set local role authenticated;

select public._probe_count(
  'delete_orphan_audio',
  $sql$
    select 1
      from storage.objects o
     where o.bucket_id = 'audio'
       and o.name = 'aaaa1111-0000-0000-0000-000000000001/'
              || '00000000-0000-0000-0000-0000000000e1.mp3'
       and public.is_artist()
       and (storage.foldername(o.name))[1] = (select auth.uid())::text
       and not exists (
         select 1
           from public.tracks t
          where t.audio_path = o.name
       )
  $sql$
);

reset role;

-- ---------------------------------------------------------------------------
-- 6. Artist names are unique, case- and space-insensitively
-- ---------------------------------------------------------------------------
select public._probe(
  'duplicate_artist_name',
  $sql$
    insert into public.artists (id, artist_name)
    values ('cccc3333-0000-0000-0000-000000000003', '  artist a  ')
  $sql$
);

-- A different name is fine, so the index is not simply rejecting everything.
select public._probe(
  'distinct_artist_name',
  $sql$
    insert into public.artists (id, artist_name)
    values ('cccc3333-0000-0000-0000-000000000003', 'Someone Else')
  $sql$
);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
-- Evidence for the two remove cases: the outcome and the identity each probe
-- ran as, both taken from what _probe() recorded at execution time. A TAP
-- diagnostic line, not a test — it adds nothing to the plan.
insert into _tap (line)
select diag(
  'remove probes — other_artists: '
  || coalesce(
       (select outcome || ' ' || coalesce(detail, 'no detail')
          from public._role_probe
         where case_name = 'remove_other_artists_track'),
       'not recorded'
     )
  || ' | nonexistent: '
  || coalesce(
       (select outcome || ' ' || coalesce(detail, 'no detail')
          from public._role_probe
         where case_name = 'remove_nonexistent_track'),
       'not recorded'
     )
  || ' — both should say caller=bbbb2222-0000-0000-0000-000000000002'
);

-- not_an_artist
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'member_publish'),
  'P0002',
  'a member who is not an artist cannot publish a track'
);

-- path_outside_artist_folder
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'foreign_folder'),
  'P0004',
  'publish_track rejects a path in another artist''s folder'
);

-- tracks_audio_path_shape (check violation)
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'foreign_folder_constraint'),
  '23514',
  'the path constraint rejects another artist''s folder even on a direct insert'
);

-- No track cap any more: 0026 dropped tracks_published_limit_trg and
-- enforce_published_track_limit(), so P0005 is unraisable and retired.
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'sixth_track'),
  'ok',
  'a sixth published track is accepted now the cap is gone'
);

-- no row matched -> track_not_found
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'remove_other_artists_track'),
  'P0008',
  'remove_my_track refuses another artist''s track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'remove_nonexistent_track'),
  'P0008',
  'remove_my_track refuses an id that belongs to nobody'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'a_still_published'),
  '6',
  'the other artist''s tracks are still published after a refused removal'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'delete_published_audio'),
  '0',
  'the delete policy does not admit audio a published track uses'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'delete_orphan_audio'),
  '1',
  'the delete policy does admit an object no track references'
);

-- 23505 unique_violation
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'duplicate_artist_name'),
  '23505',
  'two artists cannot share a name regardless of case or padding'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'distinct_artist_name'),
  'ok',
  'a genuinely different artist name is accepted'
);

-- Five from the fixture plus the sixth from case 3. Before 0026 this asserted
-- 5, proving the RAISE had not leaked a row through; it now asserts 6, proving
-- the row the cap used to refuse is really in the table.
insert into _tap (line)
select is(
  (select count(*)::int
     from public.tracks
    where artist_id = 'aaaa1111-0000-0000-0000-000000000001'
      and status = 'published'),
  6,
  'six published tracks exist, which the old cap would have refused'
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
