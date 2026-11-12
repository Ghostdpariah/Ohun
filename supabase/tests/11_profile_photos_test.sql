-- pgTAP: profile photos — slots, per-slot visibility, and the four functions
-- (0022, 0023). Plus the check_rate_limit bucket guard, which 0020 widened and
-- nothing has ever tested.
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: fixtures, probe tables, temp table, and the storage
-- objects inserted below. Nothing is kept. That RAISE is also how the results
-- reach you: the Supabase SQL Editor shows only the last statement's result, so
-- every assertion appends a line to a temp table and the exception message
-- carries the whole transcript.
--
-- Any line starting "not ok" is a failure, and the line after it says which.
--
-- MUST run inside a transaction. This file INSERTS INTO storage.objects to give
-- set_photo_slot() something to verify — rows that describe files which do not
-- exist in the bucket. Run it without the leading `begin;` and those rows
-- COMMIT, and SQL CANNOT TAKE THEM BACK: storage.objects carries a
-- protect_delete trigger that refuses DELETE from any client (42501, "Use the
-- Storage API instead"), so the only way to remove them is the Storage API or
-- the dashboard. The transaction is the cleanup. It also uses SET LOCAL ROLE,
-- which outside a transaction is silently lost, so every assertion would pass
-- for the wrong reason.
--
-- What this file does NOT test:
--
--   * The 'matches' branch of can_view_photo() resolving to anything but
--     owner-only. Matching does not exist; when M4 adds it, the branch and its
--     cases land together.
--   * That the storage SELECT policy actually calls can_view_photo(). A policy
--     cannot be exercised from here without a real object and a real signed
--     request; what is asserted is the function it delegates to, which is where
--     every decision is made.
--   * Whether a signed URL works. That is an app concern and a network one.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(53);

-- ---------------------------------------------------------------------------
-- Fixtures
--
-- Members:
--   P1  owns three photos: slot 1 everyone, slot 3 matches, slot 5 hidden
--   P2  owns none — the viewer, and the "no slot 1" case
--   P3  an artist, slot 1 everyone
--
-- Signed in, no profile:
--   U1  every not_a_member refusal
--
-- Storage objects. PH1-PH4 back the fixture rows. PH5 and PH8 are good objects
-- waiting to be recorded; PH6 declares the wrong type and PH7 is over the
-- bucket limit, which are the two checks set_photo_slot() makes that a
-- constraint cannot.
-- ---------------------------------------------------------------------------

delete from public.artists where id = '11a33333-0000-0000-0000-000000000003';

-- profiles cascade from auth.users (0001), and profile_photos cascades from
-- profiles (0022), so deleting the users is enough.
delete from auth.users where id in (
  '11a11111-0000-0000-0000-000000000001',
  '11a22222-0000-0000-0000-000000000002',
  '11a33333-0000-0000-0000-000000000003',
  '11b11111-0000-0000-0000-000000000011'
);

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   '11a11111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 'ph1.owner@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '11a22222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 'ph2.viewer@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '11a33333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'ph3.artist@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '11b11111-0000-0000-0000-000000000011',
   'authenticated', 'authenticated', 'ph.nomember@example.edu', '',
   now(), now(), now());

insert into public.profiles (id, display_name)
values
  ('11a11111-0000-0000-0000-000000000001', 'Photo One'),
  ('11a22222-0000-0000-0000-000000000002', 'Photo Two'),
  ('11a33333-0000-0000-0000-000000000003', 'Photo Three');

insert into public.artists (id, artist_name)
values ('11a33333-0000-0000-0000-000000000003', 'Photo Artist');

-- Objects. metadata is what set_photo_slot() reads: size is measured by
-- storage in production, mimetype is declared by the uploader.
--
-- `on conflict do nothing` because this file is not allowed to delete them
-- first — see the protect_delete note at the top. Inside the transaction
-- nothing here commits, so it matters in exactly one case: an earlier paste
-- that ran WITHOUT `begin;` and left these rows behind. The surviving row is
-- then identical to the one this would insert, so skipping it changes no
-- assertion. Without it, one bad paste would make this file unrunnable forever,
-- since nothing in SQL can clear the rows. No conflict target is named: the
-- unique index belongs to storage and naming it would tie this test to
-- Supabase's internal naming (the same reason 04 leaves it off).
insert into storage.objects (bucket_id, name, metadata)
values
  ('avatars',
   '11a11111-0000-0000-0000-000000000001/11c11111-0000-0000-0000-000000000021.webp',
   '{"size": 2048, "mimetype": "image/webp"}'::jsonb),
  ('avatars',
   '11a11111-0000-0000-0000-000000000001/11c22222-0000-0000-0000-000000000022.webp',
   '{"size": 2048, "mimetype": "image/webp"}'::jsonb),
  ('avatars',
   '11a11111-0000-0000-0000-000000000001/11c33333-0000-0000-0000-000000000023.webp',
   '{"size": 2048, "mimetype": "image/webp"}'::jsonb),
  ('avatars',
   '11a33333-0000-0000-0000-000000000003/11c44444-0000-0000-0000-000000000024.webp',
   '{"size": 2048, "mimetype": "image/webp"}'::jsonb),
  -- PH5 and PH8: good, not yet recorded.
  ('avatars',
   '11a11111-0000-0000-0000-000000000001/11c55555-0000-0000-0000-000000000025.webp',
   '{"size": 4096, "mimetype": "image/webp"}'::jsonb),
  ('avatars',
   '11a11111-0000-0000-0000-000000000001/11c88888-0000-0000-0000-000000000028.webp',
   '{"size": 4096, "mimetype": "image/webp"}'::jsonb),
  -- PH6: a PNG claiming to be one. The bucket would refuse this in production;
  -- this row exists to prove the function refuses it too, which is the layer
  -- that notices if the bucket config ever drifts.
  ('avatars',
   '11a11111-0000-0000-0000-000000000001/11c66666-0000-0000-0000-000000000026.webp',
   '{"size": 4096, "mimetype": "image/png"}'::jsonb),
  -- PH7: over the 1 MB limit.
  ('avatars',
   '11a11111-0000-0000-0000-000000000001/11c77777-0000-0000-0000-000000000027.webp',
   '{"size": 2097152, "mimetype": "image/webp"}'::jsonb)
on conflict do nothing;

-- The three fixture rows, inserted as the owner. position and visibility are
-- set directly: the constraints are what is under test in section 1, not
-- set_photo_slot(), which section 5 covers.
insert into public.profile_photos (id, user_id, position, visibility)
values
  ('11c11111-0000-0000-0000-000000000021',
   '11a11111-0000-0000-0000-000000000001', 1, 'everyone'),
  ('11c22222-0000-0000-0000-000000000022',
   '11a11111-0000-0000-0000-000000000001', 3, 'matches'),
  ('11c33333-0000-0000-0000-000000000023',
   '11a11111-0000-0000-0000-000000000001', 5, 'hidden'),
  ('11c44444-0000-0000-0000-000000000024',
   '11a33333-0000-0000-0000-000000000003', 1, 'everyone');

-- ---------------------------------------------------------------------------
-- Values the probes need but cannot read.
--
-- profile_photos has NO client grants, so a probe running as anon or
-- authenticated cannot select from it — including to look up a path to compare
-- against. This is the 42501-before-the-constraint trap from docs/SECURITY.md
-- lesson 3, which the first run of test 09 walked into seventeen times. Copy
-- what the probes need here, as the owner, and let them read this instead.
-- ---------------------------------------------------------------------------
drop table if exists public._fixture;

create table public._fixture (k text primary key, v text not null);

grant select on public._fixture to anon, authenticated;

insert into public._fixture (k, v)
select 'ph1_path', pp.path from public.profile_photos pp
 where pp.id = '11c11111-0000-0000-0000-000000000021';

insert into public._fixture (k, v)
select 'ph2_path', pp.path from public.profile_photos pp
 where pp.id = '11c22222-0000-0000-0000-000000000022';

insert into public._fixture (k, v)
select 'ph3_path', pp.path from public.profile_photos pp
 where pp.id = '11c33333-0000-0000-0000-000000000023';

insert into public._fixture (k, v)
select 'ph4_path', pp.path from public.profile_photos pp
 where pp.id = '11c44444-0000-0000-0000-000000000024';

insert into public._fixture (k, v)
values ('ph5_path',
  '11a11111-0000-0000-0000-000000000001/11c55555-0000-0000-0000-000000000025.webp');

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04 and 09.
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
    -- ASSERT_FAILURE is excluded from OTHERS. Nothing in 0022 raises P0004,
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

-- ===========================================================================
-- 1. The table's own rules. Run as the OWNER, so a refusal is the constraint
--    and never a missing grant.
-- ===========================================================================
reset role;

select public._probe('slot_zero_refused', $sql$
  insert into public.profile_photos (id, user_id, position)
  values ('11cffff1-0000-0000-0000-0000000000f1',
          '11a22222-0000-0000-0000-000000000002', 0)
$sql$);

select public._probe('slot_seven_refused', $sql$
  insert into public.profile_photos (id, user_id, position)
  values ('11cffff2-0000-0000-0000-0000000000f2',
          '11a22222-0000-0000-0000-000000000002', 7)
$sql$);

select public._probe('visibility_unknown_refused', $sql$
  insert into public.profile_photos (id, user_id, position, visibility)
  values ('11cffff3-0000-0000-0000-0000000000f3',
          '11a22222-0000-0000-0000-000000000002', 2, 'public')
$sql$);

select public._probe('duplicate_slot_refused', $sql$
  insert into public.profile_photos (id, user_id, position)
  values ('11cffff4-0000-0000-0000-0000000000f4',
          '11a11111-0000-0000-0000-000000000001', 1)
$sql$);

-- The generated path is the whole reason a client never sends one.
select public._probe_value('path_is_generated', $sql$
  select pp.path from public.profile_photos pp
   where pp.id = '11c11111-0000-0000-0000-000000000021'
$sql$);

-- 428C9: cannot insert into a generated column. If this ever stops raising,
-- the column has become writable and set_photo_slot()'s guarantee is gone.
select public._probe('path_not_writable', $sql$
  insert into public.profile_photos (id, user_id, position, path)
  values ('11cffff5-0000-0000-0000-0000000000f5',
          '11a22222-0000-0000-0000-000000000002', 2, 'anything/at-all.webp')
$sql$);

-- ===========================================================================
-- 2. Grants. The table is closed to clients and every door is a function.
-- ===========================================================================
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;

select public._probe('anon_select_photos',
  $sql$ select 1 from public.profile_photos limit 1 $sql$);
select public._probe('anon_my_photos',
  $sql$ select public.my_photos() $sql$);
select public._probe('anon_set_photo_slot',
  $sql$ select public.set_photo_slot(1, '11c55555-0000-0000-0000-000000000025') $sql$);
select public._probe('anon_clear_photo_slot',
  $sql$ select public.clear_photo_slot(1) $sql$);
select public._probe('anon_set_photo_visibility',
  $sql$ select public.set_photo_visibility(1, 'hidden') $sql$);
select public._probe('anon_can_view_photo',
  $sql$ select public.can_view_photo('x') $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"11a11111-0000-0000-0000-000000000001"}';
set local role authenticated;

select public._probe('member_select_photos',
  $sql$ select 1 from public.profile_photos limit 1 $sql$);
select public._probe('member_insert_photos', $sql$
  insert into public.profile_photos (id, user_id, position)
  values ('11cffff6-0000-0000-0000-0000000000f6',
          '11a11111-0000-0000-0000-000000000001', 2)
$sql$);
select public._probe('member_update_photos', $sql$
  update public.profile_photos set visibility = 'everyone'
   where user_id = '11a11111-0000-0000-0000-000000000001'
$sql$);

-- ===========================================================================
-- 3. my_photos(). Own rows only, and no argument that could point elsewhere.
-- ===========================================================================
select public._probe_count('my_photos_own_count',
  $sql$ select * from public.my_photos() $sql$);
select public._probe_value('my_photos_first_slot',
  $sql$ select slot::text from public.my_photos() limit 1 $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"11a22222-0000-0000-0000-000000000002"}';
set local role authenticated;

select public._probe_count('my_photos_viewer_count',
  $sql$ select * from public.my_photos() $sql$);

-- ===========================================================================
-- 4. can_view_photo(). The setting is the answer, for everybody.
--
-- Still signed in as P2, who owns nothing — so these are the "somebody else"
-- cases. The owner's own cases follow.
-- ===========================================================================
select public._probe_value('view_other_everyone', $sql$
  select public.can_view_photo(
    (select f.v from public._fixture f where f.k = 'ph1_path'))::text
$sql$);

select public._probe_value('view_other_matches', $sql$
  select public.can_view_photo(
    (select f.v from public._fixture f where f.k = 'ph2_path'))::text
$sql$);

select public._probe_value('view_other_hidden', $sql$
  select public.can_view_photo(
    (select f.v from public._fixture f where f.k = 'ph3_path'))::text
$sql$);

-- A malformed name must read as "no" and must not raise: an error inside a
-- policy fails the whole statement instead of refusing one row.
select public._probe_value('view_malformed',
  $sql$ select public.can_view_photo('not-a-path')::text $sql$);
select public._probe_value('view_unknown_photo', $sql$
  select public.can_view_photo(
    '11a11111-0000-0000-0000-000000000001/00000000-0000-0000-0000-00000000dead.webp'
  )::text
$sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"11a11111-0000-0000-0000-000000000001"}';
set local role authenticated;

select public._probe_value('view_own_everyone', $sql$
  select public.can_view_photo(
    (select f.v from public._fixture f where f.k = 'ph1_path'))::text
$sql$);

-- The owner sees their own hidden photo. Hidden means hidden from others.
select public._probe_value('view_own_hidden', $sql$
  select public.can_view_photo(
    (select f.v from public._fixture f where f.k = 'ph3_path'))::text
$sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"11b11111-0000-0000-0000-000000000011"}';
set local role authenticated;

select public._probe_value('view_nonmember', $sql$
  select public.can_view_photo(
    (select f.v from public._fixture f where f.k = 'ph1_path'))::text
$sql$);

select public._probe('slot_set_nonmember', $sql$
  select public.set_photo_slot(1, '11c55555-0000-0000-0000-000000000025')
$sql$);

-- ===========================================================================
-- 5. set_photo_slot(). The three object checks a constraint cannot make.
-- ===========================================================================
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"11a11111-0000-0000-0000-000000000001"}';
set local role authenticated;

select public._probe('slot_set_bad_position', $sql$
  select public.set_photo_slot(9, '11c55555-0000-0000-0000-000000000025')
$sql$);

select public._probe('slot_set_missing_object', $sql$
  select public.set_photo_slot(2, '00000000-0000-0000-0000-00000000beef')
$sql$);

select public._probe('slot_set_oversize', $sql$
  select public.set_photo_slot(2, '11c77777-0000-0000-0000-000000000027')
$sql$);

select public._probe('slot_set_wrong_type', $sql$
  select public.set_photo_slot(2, '11c66666-0000-0000-0000-000000000026')
$sql$);

-- Slot 2 is empty, so nothing is displaced and the return is null.
select public._probe_value('slot_set_ok_returns_null', $sql$
  select coalesce(
    public.set_photo_slot(2, '11c55555-0000-0000-0000-000000000025'), '<null>')
$sql$);

select public._probe_count('slot_set_row_created', $sql$
  select * from public.my_photos() where slot = 2
$sql$);

select public._probe_value('slot_set_default_visibility', $sql$
  select visibility from public.my_photos() where slot = 2
$sql$);

-- Slot 3 holds PH2 at 'matches'. Replacing it must return the displaced path
-- AND reset visibility to the default: a new picture is a new decision, and
-- inheriting a setting nobody is looking at is how a photo ends up more
-- visible than its owner meant.
select public._probe_value('slot_replace_returns_old', $sql$
  select public.set_photo_slot(3, '11c88888-0000-0000-0000-000000000028')
$sql$);

select public._probe_value('slot_replace_resets_visibility', $sql$
  select visibility from public.my_photos() where slot = 3
$sql$);

-- ===========================================================================
-- 6. clear_photo_slot(). The hole is the feature.
-- ===========================================================================
select public._probe_value('slot_clear_returns_path', $sql$
  select public.clear_photo_slot(2)
$sql$);

select public._probe_value('slot_clear_empty_is_null', $sql$
  select coalesce(public.clear_photo_slot(4), '<null>')
$sql$);

-- Clearing slot 2 must not have moved slot 5 down. Nothing shifts.
select public._probe_count('slot_clear_leaves_hole', $sql$
  select * from public.my_photos() where slot = 5
$sql$);

select public._probe('slot_clear_bad_position',
  $sql$ select public.clear_photo_slot(0) $sql$);

-- ===========================================================================
-- 7. set_photo_visibility(). Touches slot 5 and empty slots only, so the
--    cases above keep their fixtures.
-- ===========================================================================
select public._probe('visibility_set_ok',
  $sql$ select public.set_photo_visibility(5, 'everyone') $sql$);

select public._probe_value('visibility_set_stuck', $sql$
  select visibility from public.my_photos() where slot = 5
$sql$);

select public._probe('visibility_bad_value',
  $sql$ select public.set_photo_visibility(5, 'public') $sql$);

select public._probe('visibility_empty_slot',
  $sql$ select public.set_photo_visibility(6, 'hidden') $sql$);

select public._probe('visibility_bad_position',
  $sql$ select public.set_photo_visibility(9, 'hidden') $sql$);

-- ===========================================================================
-- 8. artist_photo_path(). No owner is special-cased: an artist who restricts
--    slot 1 gets a null and the page shows an initial.
-- ===========================================================================
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"11a22222-0000-0000-0000-000000000002"}';
set local role authenticated;

select public._probe_value('artist_photo_visible', $sql$
  select public.artist_photo_path('11a33333-0000-0000-0000-000000000003')
$sql$);

select public._probe_value('artist_photo_none', $sql$
  select coalesce(
    public.artist_photo_path('11a22222-0000-0000-0000-000000000002'), '<null>')
$sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"11a33333-0000-0000-0000-000000000003"}';
set local role authenticated;

select public._probe('artist_hides_primary',
  $sql$ select public.set_photo_visibility(1, 'hidden') $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"11a22222-0000-0000-0000-000000000002"}';
set local role authenticated;

select public._probe_value('artist_photo_hidden', $sql$
  select coalesce(
    public.artist_photo_path('11a33333-0000-0000-0000-000000000003'), '<null>')
$sql$);

-- ===========================================================================
-- 9. check_rate_limit()'s bucket guard (0003, widened by 0020).
--
-- Never tested before. The property is that an INVALID bucket is still
-- refused: a caller that could invent one would fragment counting and quietly
-- defeat the limit, and nothing would look wrong.
--
-- 0003 restricted the value in TWO places and 0020 widened both, so both are
-- checked here — the function's guard, and the table's CHECK.
-- ===========================================================================
reset role;
set local request.jwt.claims = '{"role":"anon"}';
set local role anon;

select public._probe('bucket_valid_ip', $sql$
  select public.check_rate_limit('ip', repeat('a', 64), 5, 3600)
$sql$);

select public._probe('bucket_valid_join_miss', $sql$
  select public.check_rate_limit('join_miss', repeat('b', 64), 5, 3600)
$sql$);

select public._probe('bucket_invalid', $sql$
  select public.check_rate_limit('made_up', repeat('c', 64), 5, 3600)
$sql$);

reset role;

-- The constraint, independently of the function. Widening one without the
-- other just moves the failure from the raise to the insert.
select public._probe('bucket_check_constraint', $sql$
  insert into public.signup_attempts (bucket, key_hash, window_start, attempts)
  values ('made_up', repeat('d', 64), now(), 1)
$sql$);

-- ===========================================================================
-- Assertions
-- ===========================================================================
reset role;

insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_zero_refused'), '23514', 'slot 0 is refused by profile_photos_position_range');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_seven_refused'), '23514', 'slot 7 is refused: there are six');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'visibility_unknown_refused'), '23514', 'an unknown visibility is refused by the constraint');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'duplicate_slot_refused'), '23505', 'one photo per slot per person');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'path_is_generated'), '11a11111-0000-0000-0000-000000000001/11c11111-0000-0000-0000-000000000021.webp', 'path is generated from user_id and id');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'path_not_writable'), '428C9', 'path cannot be supplied: it is a generated column');

insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'anon_select_photos'), '42501', 'anon cannot read profile_photos');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'anon_my_photos'), '42501', 'anon cannot call my_photos');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'anon_set_photo_slot'), '42501', 'anon cannot call set_photo_slot');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'anon_clear_photo_slot'), '42501', 'anon cannot call clear_photo_slot');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'anon_set_photo_visibility'), '42501', 'anon cannot call set_photo_visibility');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'anon_can_view_photo'), '42501', 'anon cannot call can_view_photo');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'member_select_photos'), '42501', 'a member cannot read profile_photos directly');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'member_insert_photos'), '42501', 'a member cannot insert into profile_photos');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'member_update_photos'), '42501', 'a member cannot update profile_photos');

insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'my_photos_own_count'), '3', 'my_photos returns the caller''s three slots');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'my_photos_first_slot'), '1', 'my_photos is ordered by slot');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'my_photos_viewer_count'), '0', 'my_photos returns nothing for somebody with no photos');

insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'view_other_everyone'), 'true', 'another member sees an everyone photo');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'view_other_matches'), 'false', 'another member does not see a matches photo: matching does not exist yet');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'view_other_hidden'), 'false', 'another member does not see a hidden photo');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'view_malformed'), 'false', 'a malformed path reads as no and does not raise');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'view_unknown_photo'), 'false', 'an unrecorded object is not visible to others');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'view_own_everyone'), 'true', 'the owner sees their own photo');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'view_own_hidden'), 'true', 'hidden means hidden from others, not from the owner');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'view_nonmember'), 'false', 'a session with no profile sees nothing');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_set_nonmember'), 'P0002', 'a session with no profile cannot record a photo');

insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_set_bad_position'), 'P0035', 'set_photo_slot refuses a slot outside 1 to 6');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_set_missing_object'), 'P0014', 'set_photo_slot refuses an id with no object behind it');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_set_oversize'), 'P0015', 'set_photo_slot refuses an object over the bucket limit');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_set_wrong_type'), 'P0016', 'set_photo_slot refuses an object that is not image/webp');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_set_ok_returns_null'), '<null>', 'filling an empty slot displaces nothing');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_set_row_created'), '1', 'the slot now holds a photo');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_set_default_visibility'), 'everyone', 'a new photo takes the everyone default');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_replace_returns_old'), '11a11111-0000-0000-0000-000000000001/11c22222-0000-0000-0000-000000000022.webp', 'replacing returns the displaced path so the app can delete the object');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_replace_resets_visibility'), 'everyone', 'a replacement does NOT inherit the old photo''s visibility');

insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_clear_returns_path'), '11a11111-0000-0000-0000-000000000001/11c55555-0000-0000-0000-000000000025.webp', 'clearing returns the path to delete');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_clear_empty_is_null'), '<null>', 'clearing an empty slot is not an error');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_clear_leaves_hole'), '1', 'clearing a slot does not shift the others up');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'slot_clear_bad_position'), 'P0035', 'clear_photo_slot refuses a slot outside 1 to 6');

insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'visibility_set_ok'), 'ok', 'a visibility can be set');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'visibility_set_stuck'), 'everyone', 'and it is what my_photos reports afterwards');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'visibility_bad_value'), 'P0036', 'an unknown visibility is refused by name, not as a 23514');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'visibility_empty_slot'), 'P0038', 'setting the visibility of an empty slot is its own refusal');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'visibility_bad_position'), 'P0035', 'set_photo_visibility refuses a slot outside 1 to 6');

insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'artist_photo_visible'), '11a33333-0000-0000-0000-000000000003/11c44444-0000-0000-0000-000000000024.webp', 'an artist page gets slot 1 when it is everyone');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'artist_photo_none'), '<null>', 'somebody with no slot 1 has no artist photo');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'artist_hides_primary'), 'ok', 'an artist MAY hide slot 1: no owner is special-cased');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'artist_photo_hidden'), '<null>', 'and the artist page then gets null, falling back to the initial');

insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'bucket_valid_ip'), 'ok', 'check_rate_limit still accepts ip');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'bucket_valid_join_miss'), 'ok', 'check_rate_limit accepts join_miss, which 0020 added');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'bucket_invalid'), '22023', 'check_rate_limit still REFUSES an invented bucket');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'bucket_check_constraint'), '23514', 'and signup_attempts refuses one directly, so both halves of 0020 hold');

insert into _tap (line) select * from finish();

-- The results. This raises on purpose: the message is the transcript, and the
-- exception aborts the transaction so nothing above is committed — including
-- every storage.objects row section 0 inserted.
do $$
begin
  raise exception E'\n%',
    (select string_agg(line, E'\n' order by n) from _tap);
end
$$;
