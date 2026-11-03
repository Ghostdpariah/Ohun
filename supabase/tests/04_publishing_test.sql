-- pgTAP: M3a publishing rules.
--
-- MUST run inside a transaction, because it uses SET LOCAL ROLE:
--
--   begin;
--   <paste this whole file>
--   rollback;
--
-- Running it outside a transaction silently loses the role switch and every
-- assertion below would pass for the wrong reason.
--
-- What this file does NOT test: the storage.objects policies are exercised by
-- running the same USING expression they contain, because a real DELETE against
-- storage.objects would need a live storage service. The expression is copied
-- verbatim from 0010 so a change there has to be mirrored here — if they ever
-- drift, the test stops proving anything. That is noted at each case.

create extension if not exists pgtap with schema extensions;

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
  'mmmm3333-0000-0000-0000-000000000003',
  'xxxx4444-0000-0000-0000-000000000004'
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
   'mmmm3333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'member.m@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   'xxxx4444-0000-0000-0000-000000000004',
   'authenticated', 'authenticated', 'outsider.x@example.edu', '',
   now(), now(), now());

insert into public.profiles (id, display_name)
values
  ('aaaa1111-0000-0000-0000-000000000001', 'Artist A'),
  ('bbbb2222-0000-0000-0000-000000000002', 'Artist B'),
  ('mmmm3333-0000-0000-0000-000000000003', 'Member M');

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
delete from storage.objects where name like
  'aaaa1111-0000-0000-0000-000000000001/%';

insert into storage.objects (bucket_id, name, owner_id, metadata)
values (
  'audio',
  'aaaa1111-0000-0000-0000-000000000001/'
    || '00000000-0000-0000-0000-0000000000a1.mp3',
  'aaaa1111-0000-0000-0000-000000000001',
  jsonb_build_object('size', 1024, 'mimetype', 'audio/mpeg')
);

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 03_rls_and_grants_test.sql.
-- ---------------------------------------------------------------------------
drop table if exists public._role_probe;

create table public._role_probe (
  case_name text primary key,
  outcome text not null
);

grant insert, select on public._role_probe to anon, authenticated;

create or replace function public._probe(p_case text, p_sql text)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  begin
    execute p_sql;
    insert into public._role_probe (case_name, outcome) values (p_case, 'ok');
  exception
    when others then
      insert into public._role_probe (case_name, outcome) values (p_case, sqlstate);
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
    insert into public._role_probe (case_name, outcome) values (p_case, v_count::text);
  exception
    when others then
      insert into public._role_probe (case_name, outcome) values (p_case, sqlstate);
  end;
end;
$$;

grant execute on function public._probe(text, text) to anon, authenticated;
grant execute on function public._probe_count(text, text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1. A non-artist cannot publish
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"mmmm3333-0000-0000-0000-000000000003","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'member_publish',
  $sql$
    select public.publish_track(
      'Nope', 'Hip-hop',
      'mmmm3333-0000-0000-0000-000000000003/'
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
-- 3. The sixth published track is rejected
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"aaaa1111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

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
-- B is the caller here, from the previous block's role switch.
-- ---------------------------------------------------------------------------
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
);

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
    values ('mmmm3333-0000-0000-0000-000000000003', '  artist a  ')
  $sql$
);

-- A different name is fine, so the index is not simply rejecting everything.
select public._probe(
  'distinct_artist_name',
  $sql$
    insert into public.artists (id, artist_name)
    values ('mmmm3333-0000-0000-0000-000000000003', 'Someone Else')
  $sql$
);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
-- not_an_artist
select is(
  (select outcome from public._role_probe where case_name = 'member_publish'),
  'P0002',
  'a member who is not an artist cannot publish a track'
);

-- path_outside_artist_folder
select is(
  (select outcome from public._role_probe where case_name = 'foreign_folder'),
  'P0004',
  'publish_track rejects a path in another artist''s folder'
);

-- tracks_audio_path_shape (check violation)
select is(
  (select outcome from public._role_probe where case_name = 'foreign_folder_constraint'),
  '23514',
  'the path constraint rejects another artist''s folder even on a direct insert'
);

-- track_limit_reached
select is(
  (select outcome from public._role_probe where case_name = 'sixth_track'),
  'P0005',
  'a sixth published track is rejected'
);

-- no row matched -> track_not_found
select is(
  (select outcome from public._role_probe where case_name = 'remove_other_artists_track'),
  'P0008',
  'remove_my_track refuses another artist''s track'
);

select is(
  (select outcome from public._role_probe where case_name = 'remove_nonexistent_track'),
  'P0008',
  'remove_my_track refuses an id that belongs to nobody'
);

select is(
  (select outcome from public._role_probe where case_name = 'a_still_published'),
  '5',
  'the other artist''s track is still published after a refused removal'
);

select is(
  (select outcome from public._role_probe where case_name = 'delete_published_audio'),
  '0',
  'the delete policy does not admit audio a published track uses'
);

select is(
  (select outcome from public._role_probe where case_name = 'delete_orphan_audio'),
  '1',
  'the delete policy does admit an object no track references'
);

-- 23505 unique_violation
select is(
  (select outcome from public._role_probe where case_name = 'duplicate_artist_name'),
  '23505',
  'two artists cannot share a name regardless of case or padding'
);

select is(
  (select outcome from public._role_probe where case_name = 'distinct_artist_name'),
  'ok',
  'a genuinely different artist name is accepted'
);

-- The limit trigger must not have leaked a row through its RAISE.
select is(
  (select count(*)::int
     from public.tracks
    where artist_id = 'aaaa1111-0000-0000-0000-000000000001'
      and status = 'published'),
  5,
  'exactly five published tracks exist after the rejected sixth'
);

select * from finish();

-- Cleanup for runners that do not wrap in a transaction.
drop table if exists public._role_probe;
drop function if exists public._probe(text, text);
drop function if exists public._probe_count(text, text);
