-- pgTAP: M3c avatars and the public follower count.
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything, including the storage.objects rows. That RAISE is also
-- how the results reach you: the Supabase SQL Editor shows only the last
-- statement, so every assertion appends a line to a temp table and the message
-- carries the whole transcript. Results arrive as the text of a red error; any
-- line starting "not ok" is a failure.
--
-- The harness is the one from 04–06, including `when assert_failure then`.
-- That branch is not optional: P0004 is ASSERT_FAILURE, `when others` does not
-- catch it, and an expected refusal would abort the script instead of being
-- recorded. None of the new functions use P0004 — they use P0013–P0016 — but
-- the branch stays because the next function added here might.

create extension if not exists pgtap with schema extensions;

-- Collects the TAP lines. The editor shows only the last statement, so each
-- assertion appends here and the final RAISE reads the whole table back.
create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(18);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   A  artist          — owns a photo; the subject of the visibility cases
--   M  member          — not an artist; uploads their own photo
--   N  member          — a second follower, so the count is not 0/1 noise
--   X  signed in, no profile
-- ---------------------------------------------------------------------------
delete from auth.users
 where id in (
   '7a7a1111-0000-0000-0000-000000000001',
   '7b7b2222-0000-0000-0000-000000000002',
   '7c7c3333-0000-0000-0000-000000000003',
   '7d7d4444-0000-0000-0000-000000000004'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   '7a7a1111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 'artist.a@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '7b7b2222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 'member.m@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '7c7c3333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'outsider.x@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '7d7d4444-0000-0000-0000-000000000004',
   'authenticated', 'authenticated', 'member.n@example.edu', '',
   now(), now(), now());

-- X is deliberately absent: the outsider has a session and no profile.
insert into public.profiles (id, display_name)
values
  ('7a7a1111-0000-0000-0000-000000000001', 'Artist A'),
  ('7b7b2222-0000-0000-0000-000000000002', 'Member M'),
  ('7d7d4444-0000-0000-0000-000000000004', 'Member N')
on conflict (id) do nothing;

insert into public.artists (id, artist_name)
values ('7a7a1111-0000-0000-0000-000000000001', 'Artist A');

insert into public.artist_follows (user_id, artist_id)
values
  ('7b7b2222-0000-0000-0000-000000000002', '7a7a1111-0000-0000-0000-000000000001'),
  ('7d7d4444-0000-0000-0000-000000000004', '7a7a1111-0000-0000-0000-000000000001');

-- Storage rows. Inserted directly because this is a storage table and the point
-- is set_my_photo()'s reading of metadata, not the upload path. The bucket's
-- allowed_mime_types and file_size_limit are enforced by the storage service on
-- upload, not by a constraint here — which is exactly why the oversized and
-- wrong-type objects below can exist, and why the function must check them.
insert into storage.objects (bucket_id, name, owner_id, metadata)
values
  -- A's good photo.
  ('avatars',
   '7a7a1111-0000-0000-0000-000000000001/'
     || 'aaaaaaaa-0000-0000-0000-000000000001.webp',
   '7a7a1111-0000-0000-0000-000000000001',
   jsonb_build_object('size', 51200, 'mimetype', 'image/webp')),
  -- M's good photo.
  ('avatars',
   '7b7b2222-0000-0000-0000-000000000002/'
     || 'bbbbbbbb-0000-0000-0000-000000000001.webp',
   '7b7b2222-0000-0000-0000-000000000002',
   jsonb_build_object('size', 51200, 'mimetype', 'image/webp')),
  -- Over 1 MB.
  ('avatars',
   '7b7b2222-0000-0000-0000-000000000002/'
     || 'bbbbbbbb-0000-0000-0000-000000000002.webp',
   '7b7b2222-0000-0000-0000-000000000002',
   jsonb_build_object('size', 2000000, 'mimetype', 'image/webp')),
  -- Right size, wrong type.
  ('avatars',
   '7b7b2222-0000-0000-0000-000000000002/'
     || 'bbbbbbbb-0000-0000-0000-000000000003.webp',
   '7b7b2222-0000-0000-0000-000000000002',
   jsonb_build_object('size', 51200, 'mimetype', 'image/png'))
on conflict do nothing;

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04–06.
-- ---------------------------------------------------------------------------
drop table if exists public._role_probe;

create table public._role_probe (
  case_name text primary key,
  outcome text not null,
  -- The SQLSTATE's message, plus the identity the probe ran as. Never asserted
  -- on: `outcome` is what the tests compare. Claims are transaction-scoped, so
  -- a section that forgets to set them silently inherits the previous user.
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
-- 1. set_my_photo() refuses everything it should, as M
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"7b7b2222-0000-0000-0000-000000000002","role":"authenticated"}';

set local role authenticated;

-- Someone else's folder. The object exists and is a valid WebP, so only the
-- folder check can refuse this.
select public._probe(
  'photo_other_folder',
  $sql$
    select public.set_my_photo(
      '7a7a1111-0000-0000-0000-000000000001/'
        || 'aaaaaaaa-0000-0000-0000-000000000001.webp'
    )
  $sql$
);

-- Own folder, right shape, no such object.
select public._probe(
  'photo_missing_object',
  $sql$
    select public.set_my_photo(
      '7b7b2222-0000-0000-0000-000000000002/'
        || 'bbbbbbbb-0000-0000-0000-0000000000ff.webp'
    )
  $sql$
);

select public._probe(
  'photo_too_large',
  $sql$
    select public.set_my_photo(
      '7b7b2222-0000-0000-0000-000000000002/'
        || 'bbbbbbbb-0000-0000-0000-000000000002.webp'
    )
  $sql$
);

select public._probe(
  'photo_wrong_type',
  $sql$
    select public.set_my_photo(
      '7b7b2222-0000-0000-0000-000000000002/'
        || 'bbbbbbbb-0000-0000-0000-000000000003.webp'
    )
  $sql$
);

-- And accepts a good one.
select public._probe(
  'photo_own_good',
  $sql$
    select public.set_my_photo(
      '7b7b2222-0000-0000-0000-000000000002/'
        || 'bbbbbbbb-0000-0000-0000-000000000001.webp'
    )
  $sql$
);

reset role;

select public._probe_count(
  'photo_path_recorded',
  $sql$
    select 1
      from public.profiles
     where id = '7b7b2222-0000-0000-0000-000000000002'
       and photo_path = '7b7b2222-0000-0000-0000-000000000002/'
                        || 'bbbbbbbb-0000-0000-0000-000000000001.webp'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 2. A session with no profile cannot set a photo
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"7c7c3333-0000-0000-0000-000000000003","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'photo_not_a_member',
  $sql$
    select public.set_my_photo(
      '7c7c3333-0000-0000-0000-000000000003/'
        || 'cccccccc-0000-0000-0000-000000000001.webp'
    )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 3. Visibility: an artist's photo is public to members, a member's is not
--
-- The caller is M throughout — the previous section left the claims at X, and
-- X has no profile, so these cases would have been answered for a non-member
-- without saying so.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"7b7b2222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

-- A is an artist, so M may see A's photo.
select public._probe_count(
  'artist_photo_visible',
  $sql$
    select 1
     where public.can_view_avatar('7a7a1111-0000-0000-0000-000000000001')
  $sql$
);

-- Now the other direction, as A: M is not an artist and A is not M, so M's
-- photo must be invisible. Asking this as M would return true through the
-- owner branch and prove nothing.
set local request.jwt.claims =
  '{"sub":"7a7a1111-0000-0000-0000-000000000001","role":"authenticated"}';

select public._probe_count(
  'member_photo_hidden',
  $sql$
    select 1
     where public.can_view_avatar('7b7b2222-0000-0000-0000-000000000002')
  $sql$
);

-- X has a session but no profile. is_member() is the first branch, so even an
-- artist's photo is out of reach — the same gate as every other read.
set local request.jwt.claims =
  '{"sub":"7c7c3333-0000-0000-0000-000000000003","role":"authenticated"}';

select public._probe_count(
  'nonmember_sees_nothing',
  $sql$
    select 1
     where public.can_view_avatar('7a7a1111-0000-0000-0000-000000000001')
  $sql$
);

-- ---------------------------------------------------------------------------
-- 4. The owner always sees their own photo
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"7b7b2222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count(
  'owner_sees_own',
  $sql$
    select 1
     where public.can_view_avatar('7b7b2222-0000-0000-0000-000000000002')
  $sql$
);

-- ---------------------------------------------------------------------------
-- 5. anon cannot call any of the new functions
-- ---------------------------------------------------------------------------
reset role;
set local role anon;

select public._probe(
  'anon_can_view',
  $sql$
    select public.can_view_avatar('7a7a1111-0000-0000-0000-000000000001')
  $sql$
);

select public._probe(
  'anon_set_photo',
  $sql$
    select public.set_my_photo(
      '7b7b2222-0000-0000-0000-000000000002/'
        || 'bbbbbbbb-0000-0000-0000-000000000001.webp'
    )
  $sql$
);

select public._probe(
  'anon_clear_photo',
  $sql$
    select public.clear_my_photo()
  $sql$
);

select public._probe(
  'anon_follower_count',
  $sql$
    select public.artist_follower_count('7a7a1111-0000-0000-0000-000000000001')
  $sql$
);

-- ---------------------------------------------------------------------------
-- 6. artist_follower_count(): a number, and only a number
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"7b7b2222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count(
  'follower_count',
  $sql$
    select 1
     where public.artist_follower_count(
             '7a7a1111-0000-0000-0000-000000000001'
           ) = 2
  $sql$
);

-- ---------------------------------------------------------------------------
-- 7. Clearing the photo
-- ---------------------------------------------------------------------------
select public._probe(
  'photo_cleared',
  $sql$
    select public.clear_my_photo()
  $sql$
);

reset role;

select public._probe_count(
  'photo_path_null',
  $sql$
    select 1
      from public.profiles
     where id = '7b7b2222-0000-0000-0000-000000000002'
       and photo_path is null
  $sql$
);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
-- Evidence: who each probe ran as, and what it saw. A TAP diagnostic, not a
-- test — it adds nothing to the plan.
insert into _tap (line)
select diag(
  'probe callers — '
  || coalesce((select string_agg(case_name || '=' || coalesce(detail, '?'), '; '
                                 order by case_name)
                 from public._role_probe), 'none')
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'photo_other_folder'),
  'P0013',
  'a photo path in another user''s folder is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'photo_missing_object'),
  'P0014',
  'a photo path with no storage object is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'photo_too_large'),
  'P0015',
  'an object over 1 MB is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'photo_wrong_type'),
  'P0016',
  'an object that is not image/webp is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'photo_own_good'),
  'ok',
  'a valid photo in the caller''s own folder is accepted'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'photo_path_recorded'),
  '1',
  'set_my_photo records the path on the caller''s profile'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'photo_not_a_member'),
  'P0002',
  'a session with no profile cannot set a photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'artist_photo_visible'),
  '1',
  'an artist''s photo is visible to another member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'member_photo_hidden'),
  '0',
  'a non-artist''s photo is not visible to another member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'nonmember_sees_nothing'),
  '0',
  'a session with no profile sees no photo, not even an artist''s'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'owner_sees_own'),
  '1',
  'the owner always sees their own photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_can_view'),
  '42501',
  'anon cannot call can_view_avatar'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_set_photo'),
  '42501',
  'anon cannot call set_my_photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_clear_photo'),
  '42501',
  'anon cannot call clear_my_photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_follower_count'),
  '42501',
  'anon cannot call artist_follower_count'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'follower_count'),
  '1',
  'artist_follower_count returns the number of followers'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'photo_cleared'),
  'ok',
  'clear_my_photo succeeds for a member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'photo_path_null'),
  '1',
  'clear_my_photo nulls the recorded path'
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
