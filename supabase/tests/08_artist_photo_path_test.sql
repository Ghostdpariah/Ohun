-- pgTAP: artist_photo_path() (0015, rewritten against profile_photos in 0022).
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises, which aborts the transaction and discards the
-- fixtures. That RAISE is also how the results reach you: the Supabase SQL
-- Editor shows only the last statement, so every assertion appends a line to a
-- temp table and the message carries the whole transcript. Results arrive as
-- the text of a red error; any line starting "not ok" is a failure.
--
-- Same harness as 04–07, including `when assert_failure then`: P0004 is
-- ASSERT_FAILURE, `when others` does not catch it, and an expected refusal
-- would abort the script instead of being recorded. Nothing here raises P0004,
-- but the branch stays so the harness is one shape everywhere.
--
-- What is under test is one function with one job: return somebody's slot 1
-- photo path when the caller is allowed to see it, and null otherwise. The
-- permission rule itself is can_view_photo()'s, which artist_photo_path() calls
-- since 0022 (test 11 covers it in depth); this file is about the reader that
-- sits on top of it.
--
-- HISTORY, because this file was stale for a while: it was written against the
-- 0015 function, which read profiles.photo_path and asked can_view_avatar(), and
-- its fixtures put a path on that column. 0022 moved photos into profile_photos
-- and rewrote the function, so those fixtures read as "no photo" and two of the
-- five assertions would have failed. The fixtures below are the 0022 equivalent
-- of the same situations, and the assertions are unchanged.
--
-- THE ROLE MUST BE RESET BEFORE THE ASSERTIONS. The last probe runs as `anon`,
-- and the assertions append to a temp table that anon cannot write: the first
-- run of this file died with 42501 on `_tap` for exactly that reason.

create extension if not exists pgtap with schema extensions;

-- Collects the TAP lines. The editor shows only the last statement, so each
-- assertion appends here and the final RAISE reads the whole table back.
create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(5);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   A  artist, photo for everyone  — the path other members should be able to read
--   M  member, not an artist       — a photo set to Hidden: nobody else may read it
--   X  signed in, no profile
--
-- Ids are all valid hex: 'g' or 'z' in a uuid literal is a cast error, not a
-- test failure, and the earlier files had to be repaired for exactly that.
-- The delete is scoped to these three ids and nothing else.
-- ---------------------------------------------------------------------------
delete from auth.users
 where id in (
   '8a8a1111-0000-0000-0000-000000000001',
   '8b8b2222-0000-0000-0000-000000000002',
   '8c8c3333-0000-0000-0000-000000000003'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   '8a8a1111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 'artist.a@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '8b8b2222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 'member.m@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '8c8c3333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'outsider.x@example.edu', '',
   now(), now(), now());

-- X is deliberately absent: the outsider has a session and no profile.
insert into public.profiles (id, display_name)
values
  ('8a8a1111-0000-0000-0000-000000000001', 'Artist A'),
  ('8b8b2222-0000-0000-0000-000000000002', 'Member M')
on conflict (id) do update
  set display_name = excluded.display_name;

-- Photos live in profile_photos since 0022, which has NO client grants, so this
-- runs as the owner. `path` is GENERATED as <user_id>/<id>.webp, and the ids
-- here are chosen so the generated paths are exactly the strings the
-- assertions compare against, as they were when the column held them by hand.
--
-- M's photo is HIDDEN. Before 0022 "a photo nobody else may read" was the
-- default for a non-artist; the default is now Everyone, so the same situation
-- has to be said out loud.
insert into public.profile_photos (id, user_id, position, visibility)
values
  ('aaaaaaaa-0000-0000-0000-000000000001',
   '8a8a1111-0000-0000-0000-000000000001', 1, 'everyone'),
  ('bbbbbbbb-0000-0000-0000-000000000002',
   '8b8b2222-0000-0000-0000-000000000002', 1, 'hidden');

insert into public.artists (id, artist_name)
values ('8a8a1111-0000-0000-0000-000000000001', 'Artist A')
on conflict (id) do nothing;

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04–07.
-- ---------------------------------------------------------------------------
drop table if exists public._role_probe;

create table public._role_probe (
  case_name text primary key,
  outcome text not null,
  -- The SQLSTATE's message, plus the identity the probe ran as:
  --   'caller=<uuid|anon> msg=<sqlerrm>'
  -- Never asserted on: `outcome` is what the tests compare. Recorded so a case
  -- that ran as the wrong user is visible instead of being inferred.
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
    values (
      p_case,
      'ok',
      'caller=' || coalesce((select auth.uid())::text, 'anon')
    )
    on conflict (case_name) do update
      set outcome = excluded.outcome,
          detail  = excluded.detail;
  exception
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
-- 1. A member reads an artist's path — caller M
--
-- A's photo is set to Everyone, so can_view_photo() lets any member see it.
-- Asserting the exact string, not just "not null": a function that returned the
-- caller's own path here would pass a null check.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"8b8b2222-0000-0000-0000-000000000002","role":"authenticated"}';

set local role authenticated;

select public._probe_count(
  'member_reads_artist_path',
  $sql$
    select 1
     where public.artist_photo_path('8a8a1111-0000-0000-0000-000000000001')
           = '8a8a1111-0000-0000-0000-000000000001/'
             || 'aaaaaaaa-0000-0000-0000-000000000001.webp'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 2. A member gets null for somebody's hidden photo — caller A
--
-- M owns a photo set to Hidden, and A is not M, so the answer is null. Asking
-- this as M would return M's own path through the owner branch and prove
-- nothing.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"8a8a1111-0000-0000-0000-000000000001","role":"authenticated"}';

select public._probe_count(
  'member_gets_null_for_nonartist',
  $sql$
    select 1
     where public.artist_photo_path('8b8b2222-0000-0000-0000-000000000002')
           is null
  $sql$
);

-- ---------------------------------------------------------------------------
-- 3. An owner reads their own path — caller M
--
-- The owner branch does not care whether the owner is an artist.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"8b8b2222-0000-0000-0000-000000000002","role":"authenticated"}';

select public._probe_count(
  'owner_reads_own_path',
  $sql$
    select 1
     where public.artist_photo_path('8b8b2222-0000-0000-0000-000000000002')
           = '8b8b2222-0000-0000-0000-000000000002/'
             || 'bbbbbbbb-0000-0000-0000-000000000002.webp'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 4. A signed-in session with no profile gets null — caller X
--
-- X passes the grant but fails is_member(), which is the first branch of
-- can_view_photo(). Even an Everyone photo is out of reach.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"8c8c3333-0000-0000-0000-000000000003","role":"authenticated"}';

select public._probe_count(
  'nonmember_gets_null',
  $sql$
    select 1
     where public.artist_photo_path('8a8a1111-0000-0000-0000-000000000001')
           is null
  $sql$
);

-- ---------------------------------------------------------------------------
-- 5. anon cannot call it — caller anon
-- ---------------------------------------------------------------------------
reset role;
set local role anon;

select public._probe(
  'anon_cannot_call',
  $sql$
    select public.artist_photo_path('8a8a1111-0000-0000-0000-000000000001')
  $sql$
);

-- ---------------------------------------------------------------------------
-- Assertions
--
-- The last probe above ran as anon. _tap is a temp table owned by the session's
-- own role, which anon cannot write, so without this the first INSERT below
-- fails with 42501. The same reset sits before the assertions in 04-07 and 09-14.
-- ---------------------------------------------------------------------------
reset role;

-- Evidence: who each probe ran as, taken from what _probe() recorded at
-- execution time. A TAP diagnostic, not a test — it adds nothing to the plan.
insert into _tap (line)
select diag(
  'probe callers — '
  || coalesce(
       (select string_agg(case_name || '=' || coalesce(detail, '?'), '; '
                          order by case_name)
          from public._role_probe),
       'none'
     )
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'member_reads_artist_path'),
  '1',
  'a member gets an artist''s photo path'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'member_gets_null_for_nonartist'),
  '1',
  'a member gets null for somebody else''s hidden photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'owner_reads_own_path'),
  '1',
  'an owner gets their own photo path'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'nonmember_gets_null'),
  '1',
  'a signed-in session with no profile gets null'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_cannot_call'),
  '42501',
  'anon cannot call artist_photo_path'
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
