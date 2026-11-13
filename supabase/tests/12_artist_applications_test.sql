-- pgTAP: artist applications and the team roster (0024, 0025).
--
-- RUN THIS AFTER 0025, not before. Three assertions cover decide_application()
-- returning the applicant's address, which 0025 adds; against 0024 alone they
-- fail with 42703 (no such column) and the other 55 still pass.
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: fixtures, probe tables, temp table, the applications,
-- the artists rows and the referral links their trigger created. Nothing is
-- kept. That RAISE is also how the results reach you: the Supabase SQL Editor
-- shows only the last statement's result, so every assertion appends a line to
-- a temp table and the exception message carries the whole transcript.
--
-- Any line starting "not ok" is a failure, and the line after it says which.
--
-- MUST run inside a transaction. This file writes public.profiles,
-- public.artists and public.artist_applications, and it calls set_manager()
-- and set_admin() against FIXTURE members. Run it without the leading `begin;`
-- and those writes commit. It also uses SET LOCAL ROLE, which outside a
-- transaction is silently lost, so every assertion would pass for the wrong
-- reason.
--
-- ---------------------------------------------------------------------------
-- What this file does NOT test, and why
--
-- set_admin()'s last-admin refusal (P0044). The guard asks whether the change
-- would leave the whole campus with no admin, so provoking it needs a database
-- with exactly ONE admin. Yours has at least one real admin plus the two this
-- file creates, so the refusal cannot fire here, and the only way to make it
-- fire would be to demote your real admins mid-test — which this file will not
-- do, because a paste that ran outside a transaction would then leave you
-- locked out of your own admin screens.
--
-- The positive half IS covered: assertion 51 demotes an admin while others
-- remain and expects it to succeed, which is the branch the guard must not
-- block. To see the refusal, run this by hand in a scratch transaction:
--
--   begin;
--     update public.profiles set is_admin = false
--      where is_admin and id <> '<your admin id>';
--     select public.set_admin('<your email>', false);  -- expect P0044
--   rollback;
--
-- Also not tested: that two managers racing on one application serialise. The
-- FOR UPDATE in decide_application() is what makes the second one get P0041,
-- and a single session cannot block against itself.
-- ---------------------------------------------------------------------------

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(58);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   U1  Twelve Applicant   applies, is approved
--   U2  Twelve Second      applies, is declined
--   U3  Twelve Manager     is_manager; applies, and cannot decide their own
--   U4  Twelve Admin       is_admin; applies, and CAN decide their own
--   U5  Twelve Artist      already in public.artists as 'Twelve Act'
--   U7  Twelve Spare       a plain member: the set_manager/set_admin target
--
--   U6  signed in, NO profile — every not_a_member refusal
-- ---------------------------------------------------------------------------

-- referral_links.owner_id is ON DELETE SET NULL, not cascade, so the links the
-- 0016 triggers make for these fixtures would outlive the users. Deleted first
-- and by owner, which is the only thing that can.
delete from public.referral_links
 where owner_id in (
   '12a11111-0000-0000-0000-000000000001',
   '12a22222-0000-0000-0000-000000000002',
   '12a33333-0000-0000-0000-000000000003',
   '12a44444-0000-0000-0000-000000000004',
   '12a55555-0000-0000-0000-000000000005',
   '12a66666-0000-0000-0000-000000000006'
 );

delete from public.artists
 where id in (
   '12a11111-0000-0000-0000-000000000001',
   '12a44444-0000-0000-0000-000000000004',
   '12a55555-0000-0000-0000-000000000005',
   '12a66666-0000-0000-0000-000000000006'
 );

-- profiles cascade from auth.users (0001), and artist_applications cascades
-- from profiles (0024), so deleting the users clears the rest.
delete from auth.users
 where id in (
   '12a11111-0000-0000-0000-000000000001',
   '12a22222-0000-0000-0000-000000000002',
   '12a33333-0000-0000-0000-000000000003',
   '12a44444-0000-0000-0000-000000000004',
   '12a55555-0000-0000-0000-000000000005',
   '12a66666-0000-0000-0000-000000000006',
   '12b11111-0000-0000-0000-000000000011'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   '12a11111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 't12.applicant@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '12a22222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 't12.second@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '12a33333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 't12.manager@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '12a44444-0000-0000-0000-000000000004',
   'authenticated', 'authenticated', 't12.admin@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '12a55555-0000-0000-0000-000000000005',
   'authenticated', 'authenticated', 't12.artist@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '12a66666-0000-0000-0000-000000000006',
   'authenticated', 'authenticated', 't12.spare@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '12b11111-0000-0000-0000-000000000011',
   'authenticated', 'authenticated', 't12.nomember@example.edu', '',
   now(), now(), now());

insert into public.profiles (id, display_name, is_manager, is_admin)
values
  ('12a11111-0000-0000-0000-000000000001', 'Twelve Applicant', false, false),
  ('12a22222-0000-0000-0000-000000000002', 'Twelve Second',    false, false),
  ('12a33333-0000-0000-0000-000000000003', 'Twelve Manager',   true,  false),
  ('12a44444-0000-0000-0000-000000000004', 'Twelve Admin',     false, true),
  ('12a55555-0000-0000-0000-000000000005', 'Twelve Artist',    false, false),
  ('12a66666-0000-0000-0000-000000000006', 'Twelve Spare',     false, false);

-- U5 is an artist before anything else happens, which is both the
-- already_artist case and the name the artist_name_taken cases collide with.
insert into public.artists (id, artist_name)
values ('12a55555-0000-0000-0000-000000000005', 'Twelve Act');

-- One pending row that exists for section 1 alone. Its name is outside the
-- 'T12 %' prefix every later count filters on, so it never joins a queue
-- another assertion is counting.
insert into public.artist_applications (user_id, artist_name)
values ('12a66666-0000-0000-0000-000000000006', 'Spare Fixture');

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04, 09 and 11.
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
    -- ASSERT_FAILURE is excluded from OTHERS. Nothing in 0024 raises P0004,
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

select public._probe('status_unknown_refused', $sql$
  insert into public.artist_applications (user_id, artist_name, status)
  values ('12a22222-0000-0000-0000-000000000002', 'T12 Bad', 'maybe')
$sql$);

select public._probe('name_blank_refused', $sql$
  insert into public.artist_applications (user_id, artist_name)
  values ('12a22222-0000-0000-0000-000000000002', '   ')
$sql$);

select public._probe('name_too_long_refused', $sql$
  insert into public.artist_applications (user_id, artist_name)
  values ('12a22222-0000-0000-0000-000000000002', repeat('x', 41))
$sql$);

select public._probe('name_control_refused', $sql$
  insert into public.artist_applications (user_id, artist_name)
  values ('12a22222-0000-0000-0000-000000000002', E'T12\tTab')
$sql$);

-- U7 already has one open application, from the fixtures above.
select public._probe('second_pending_refused', $sql$
  insert into public.artist_applications (user_id, artist_name)
  values ('12a66666-0000-0000-0000-000000000006', 'Spare Again')
$sql$);

-- The two halves of artist_applications_decision_complete.
select public._probe('pending_with_decision_refused', $sql$
  insert into public.artist_applications
    (user_id, artist_name, status, decided_at)
  values ('12a22222-0000-0000-0000-000000000002', 'T12 Bad',
          'pending', now())
$sql$);

select public._probe('decided_without_time_refused', $sql$
  insert into public.artist_applications (user_id, artist_name, status)
  values ('12a22222-0000-0000-0000-000000000002', 'T12 Bad', 'approved')
$sql$);

-- ===========================================================================
-- 2. Grants. The table has none, and neither role may reach it directly.
-- ===========================================================================
reset role;
set local request.jwt.claims = '{"role":"anon"}';
set local role anon;

select public._probe('anon_select_applications',
  $sql$ select 1 from public.artist_applications limit 1 $sql$);

select public._probe('anon_apply',
  $sql$ select public.apply_to_be_artist('T12 Anon', true) $sql$);

select public._probe('anon_list_managers',
  $sql$ select * from public.list_managers() $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a11111-0000-0000-0000-000000000001"}';
set local role authenticated;

select public._probe('member_select_applications',
  $sql$ select 1 from public.artist_applications limit 1 $sql$);

select public._probe('member_insert_applications', $sql$
  insert into public.artist_applications (user_id, artist_name)
  values ('12a11111-0000-0000-0000-000000000001', 'T12 Sneak')
$sql$);

-- set_admin() exists now, and it must NOT have come with a column privilege.
-- The only way to move this column is still the function.
select public._probe('member_update_is_admin', $sql$
  update public.profiles set is_admin = true
   where id = '12a11111-0000-0000-0000-000000000001'
$sql$);

-- ===========================================================================
-- 3. apply_to_be_artist()
-- ===========================================================================
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12b11111-0000-0000-0000-000000000011"}';
set local role authenticated;

select public._probe('apply_not_member',
  $sql$ select public.apply_to_be_artist('T12 Nobody', true) $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a11111-0000-0000-0000-000000000001"}';
set local role authenticated;

select public._probe('apply_no_consent',
  $sql$ select public.apply_to_be_artist('T12 One', false) $sql$);

select public._probe('apply_blank_name',
  $sql$ select public.apply_to_be_artist('   ', true) $sql$);

-- Lower case on purpose: artists_name_unique is case- and whitespace-
-- insensitive, and the function's check has to match it or the two would
-- disagree about the same name.
select public._probe('apply_name_taken',
  $sql$ select public.apply_to_be_artist('  twelve act  ', true) $sql$);

select public._probe('apply_ok',
  $sql$ select public.apply_to_be_artist('T12 One', true) $sql$);

select public._probe('apply_twice',
  $sql$ select public.apply_to_be_artist('T12 One Again', true) $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a55555-0000-0000-0000-000000000005"}';
set local role authenticated;

select public._probe('apply_already_artist',
  $sql$ select public.apply_to_be_artist('T12 Five', true) $sql$);

-- ===========================================================================
-- 4. my_artist_application()
-- ===========================================================================
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a11111-0000-0000-0000-000000000001"}';
set local role authenticated;

select public._probe_count('my_app_count',
  $sql$ select * from public.my_artist_application() $sql$);

select public._probe_value('my_app_status',
  $sql$ select r.status from public.my_artist_application() r $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a22222-0000-0000-0000-000000000002"}';
set local role authenticated;

select public._probe_count('my_app_other_count',
  $sql$ select * from public.my_artist_application() $sql$);

-- ---------------------------------------------------------------------------
-- The queue the rest of the file decides on. Inserted directly, as the owner:
-- apply_to_be_artist() is section 3's subject and has already been proved, and
-- these three only need to exist.
-- ---------------------------------------------------------------------------
reset role;

insert into public.artist_applications (user_id, artist_name)
values
  ('12a22222-0000-0000-0000-000000000002', 'T12 Two'),
  ('12a33333-0000-0000-0000-000000000003', 'T12 Three'),
  ('12a44444-0000-0000-0000-000000000004', 'T12 Four');

-- ---------------------------------------------------------------------------
-- Values the probes need but cannot read.
--
-- artist_applications has NO client grants, so a probe running as a member or
-- a manager cannot look up an application id to pass to decide_application().
-- This is the 42501-before-the-refusal trap from docs/SECURITY.md lesson 3: a
-- probe that tried would record 42501 and look like a working test of the role
-- check it never reached. Copy the ids here, as the owner, and let the probes
-- read this instead.
--
-- list_pending_applications() could supply three of the four, but not the one
-- that matters most — decide_again needs the id of an application that has
-- already LEFT the queue.
-- ---------------------------------------------------------------------------
drop table if exists public._fixture;

create table public._fixture (k text primary key, v text not null);

grant select on public._fixture to anon, authenticated;

-- Scoped to the fixture users as well as the names: a real application that
-- happened to share one of these names would otherwise collide on this
-- table's primary key and take the whole file down.
insert into public._fixture (k, v)
select 'app_' || a.artist_name, a.id::text
  from public.artist_applications a
 where a.artist_name in ('T12 One', 'T12 Two', 'T12 Three', 'T12 Four')
   and a.user_id in (
     '12a11111-0000-0000-0000-000000000001',
     '12a22222-0000-0000-0000-000000000002',
     '12a33333-0000-0000-0000-000000000003',
     '12a44444-0000-0000-0000-000000000004'
   );

-- ===========================================================================
-- 5. my_roles(). One row, four answers, and an admin counts as a manager.
-- ===========================================================================
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a11111-0000-0000-0000-000000000001"}';
set local role authenticated;

select public._probe_value('roles_member_artist',
  $sql$ select r.is_artist::text from public.my_roles() r $sql$);

select public._probe_value('roles_member_status',
  $sql$ select r.application_status from public.my_roles() r $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a55555-0000-0000-0000-000000000005"}';
set local role authenticated;

select public._probe_value('roles_artist',
  $sql$ select r.is_artist::text from public.my_roles() r $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a33333-0000-0000-0000-000000000003"}';
set local role authenticated;

select public._probe_value('roles_manager_is_manager',
  $sql$ select r.is_manager::text from public.my_roles() r $sql$);

select public._probe_value('roles_manager_is_admin',
  $sql$ select r.is_admin::text from public.my_roles() r $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a44444-0000-0000-0000-000000000004"}';
set local role authenticated;

select public._probe_value('roles_admin_is_manager',
  $sql$ select r.is_manager::text from public.my_roles() r $sql$);

-- ===========================================================================
-- 6. list_pending_applications()
-- ===========================================================================
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a33333-0000-0000-0000-000000000003"}';
set local role authenticated;

select public._probe_count('pending_list_count', $sql$
  select * from public.list_pending_applications() r
   where r.artist_name like 'T12 %'
$sql$);

select public._probe_value('pending_list_name', $sql$
  select r.display_name from public.list_pending_applications() r
   where r.artist_name = 'T12 One'
$sql$);

-- The shape is part of the contract: a manager decides whether a NAME may
-- publish, and never sees the person's address.
select public._probe('pending_list_no_email', $sql$
  select r.email from public.list_pending_applications() r
$sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a11111-0000-0000-0000-000000000001"}';
set local role authenticated;

select public._probe('pending_list_member_refused',
  $sql$ select * from public.list_pending_applications() $sql$);

-- ===========================================================================
-- 7. decide_application()
-- ===========================================================================
-- Every id below comes from _fixture, never from artist_applications. A member
-- reading that table gets 42501, which would be recorded as the outcome and
-- would hide whether the role check in the function fired at all.
select public._probe('decide_member_refused', $sql$
  select * from public.decide_application(
    (select f.v::uuid from public._fixture f where f.k = 'app_T12 One'), true)
$sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a33333-0000-0000-0000-000000000003"}';
set local role authenticated;

select public._probe('decide_own_refused', $sql$
  select * from public.decide_application(
    (select f.v::uuid from public._fixture f where f.k = 'app_T12 Three'), true)
$sql$);

select public._probe_value('decide_approve', $sql$
  select d.status from public.decide_application(
    (select f.v::uuid from public._fixture f where f.k = 'app_T12 One'),
    true) d
$sql$);

select public._probe_value('decide_decline', $sql$
  select d.status from public.decide_application(
    (select f.v::uuid from public._fixture f where f.k = 'app_T12 Two'),
    false) d
$sql$);

-- The seam worth testing: approving wrote public.artists, and 0016's
-- after-insert trigger wrote the artist's referral link in the same
-- transaction. Both read as the OWNER, because referral_links has no client
-- grants at all.
reset role;

select public._probe_count('artists_row_created', $sql$
  select 1 from public.artists a
   where a.id = '12a11111-0000-0000-0000-000000000001'
     and a.artist_name = 'T12 One'
$sql$);

select public._probe_count('artist_link_created', $sql$
  select 1 from public.referral_links l
   where l.owner_id = '12a11111-0000-0000-0000-000000000001'
     and l.kind = 'artist'
$sql$);

-- The decided row is gone from the queue, so a second manager gets the same
-- answer as a stale screen.
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a33333-0000-0000-0000-000000000003"}';
set local role authenticated;

select public._probe('decide_again', $sql$
  select * from public.decide_application(
    (select f.v::uuid from public._fixture f where f.k = 'app_T12 One'), true)
$sql$);

-- An admin may decide their own.
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a44444-0000-0000-0000-000000000004"}';
set local role authenticated;

select public._probe_value('decide_own_admin_ok', $sql$
  select d.status from public.decide_application(
    (select f.v::uuid from public._fixture f where f.k = 'app_T12 Four'),
    true) d
$sql$);

-- The name goes to somebody else while the application waits. The apply-time
-- check cannot prevent this; the decide-time one is why it is not a hole.
reset role;

insert into public.artists (id, artist_name)
values ('12a66666-0000-0000-0000-000000000006', 'T12 Three');

set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a44444-0000-0000-0000-000000000004"}';
set local role authenticated;

select public._probe('decide_name_taken', $sql$
  select * from public.decide_application(
    (select f.v::uuid from public._fixture f where f.k = 'app_T12 Three'), true)
$sql$);

-- A decline is not the end of it. The partial index only covers PENDING rows,
-- so the declined one stays as the record and a new one can be opened.
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a22222-0000-0000-0000-000000000002"}';
set local role authenticated;

select public._probe('reapply_after_decline',
  $sql$ select public.apply_to_be_artist('T12 Two Again', true) $sql$);

-- ---------------------------------------------------------------------------
-- 0025: the applicant's address comes back WITH the decision, on both paths.
--
-- This is the only place an applicant's address is readable. The id comes from
-- list_pending_applications(), which still carries no address of its own —
-- that separation is the point, so both halves are exercised here.
-- ---------------------------------------------------------------------------
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a44444-0000-0000-0000-000000000004"}';
set local role authenticated;

select public._probe_value('decide_approve_email', $sql$
  select d.applicant_email from public.decide_application(
    (select r.id from public.list_pending_applications() r
      where r.artist_name = 'T12 Two Again'), true) d
$sql$);

select public._probe_value('decide_decline_email', $sql$
  select d.applicant_email from public.decide_application(
    (select r.id from public.list_pending_applications() r
      where r.artist_name = 'Spare Fixture'), false) d
$sql$);

-- ===========================================================================
-- 8. set_manager() and set_admin()
-- ===========================================================================
reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a11111-0000-0000-0000-000000000001"}';
set local role authenticated;

select public._probe('set_manager_member_refused',
  $sql$ select * from public.set_manager('t12.spare@example.edu', true) $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a33333-0000-0000-0000-000000000003"}';
set local role authenticated;

-- A manager is not an admin, and this is the boundary between the two roles.
select public._probe('set_manager_manager_refused',
  $sql$ select * from public.set_manager('t12.spare@example.edu', true) $sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a44444-0000-0000-0000-000000000004"}';
set local role authenticated;

select public._probe_value('set_manager_ok_name', $sql$
  select s.display_name
    from public.set_manager('  T12.Spare@Example.edu  ', true) s
$sql$);

select public._probe_value('set_manager_ok_flag', $sql$
  select s.is_manager::text
    from public.set_manager('t12.spare@example.edu', true) s
$sql$);

select public._probe('set_manager_unknown_email',
  $sql$ select * from public.set_manager('nobody@example.edu', true) $sql$);

-- An auth user with no profile is not a member and cannot hold a role.
select public._probe('set_manager_no_profile_email',
  $sql$ select * from public.set_manager('t12.nomember@example.edu', true) $sql$);

select public._probe('set_manager_invalid_email',
  $sql$ select * from public.set_manager('nope', true) $sql$);

select public._probe_value('set_admin_ok', $sql$
  select s.is_admin::text
    from public.set_admin('t12.spare@example.edu', true) s
$sql$);

-- Demoting an admin while others remain must work: it is the branch the
-- last-admin guard has to leave alone.
select public._probe_value('set_admin_demote_ok', $sql$
  select s.is_admin::text
    from public.set_admin('t12.spare@example.edu', false) s
$sql$);

-- ===========================================================================
-- 9. list_managers()
-- ===========================================================================
select public._probe_count('managers_has_fixture', $sql$
  select * from public.list_managers() r
   where r.display_name = 'Twelve Manager'
$sql$);

select public._probe_value('managers_email', $sql$
  select r.email from public.list_managers() r
   where r.display_name = 'Twelve Manager'
$sql$);

select public._probe_count('managers_excludes_member', $sql$
  select * from public.list_managers() r
   where r.display_name = 'Twelve Applicant'
$sql$);

reset role;
set local request.jwt.claims =
  '{"role":"authenticated","sub":"12a33333-0000-0000-0000-000000000003"}';
set local role authenticated;

select public._probe('managers_manager_refused',
  $sql$ select * from public.list_managers() $sql$);

-- ===========================================================================
-- Assertions
-- ===========================================================================
reset role;

-- 1. The table's own rules
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'status_unknown_refused'), '23514', 'status is a closed list');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'name_blank_refused'), '23514', 'a blank artist_name is refused, like public.artists');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'name_too_long_refused'), '23514', '41 characters is refused, like public.artists');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'name_control_refused'), '23514', 'a control character is refused, like public.artists');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'second_pending_refused'), '23505', 'one open application per person, enforced by the partial index');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'pending_with_decision_refused'), '23514', 'a pending row cannot carry a decision');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decided_without_time_refused'), '23514', 'a decided row cannot be missing its time');

-- 2. Grants
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'anon_select_applications'), '42501', 'anon cannot read artist_applications');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'anon_apply'), '42501', 'anon cannot call apply_to_be_artist');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'anon_list_managers'), '42501', 'anon cannot call list_managers');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'member_select_applications'), '42501', 'a member cannot read artist_applications either');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'member_insert_applications'), '42501', 'and cannot write one directly');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'member_update_is_admin'), '42501', 'set_admin did NOT come with a column grant on profiles.is_admin');

-- 3. apply_to_be_artist()
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'apply_not_member'), 'P0031', 'a signed-in non-member cannot apply');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'apply_no_consent'), 'P0023', 'the rights confirmation is required, like accept_terms');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'apply_blank_name'), 'P0029', 'a blank name is a code, not a bare 23514');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'apply_name_taken'), 'P0042', 'a taken name is refused at apply time, case- and space-insensitively');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'apply_ok'), 'ok', 'a member applies');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'apply_twice'), 'P0040', 'and cannot apply again while that one is open');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'apply_already_artist'), 'P0039', 'an artist cannot apply to be one');

-- 4. my_artist_application()
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'my_app_count'), '1', 'the applicant gets exactly their own latest row');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'my_app_status'), 'pending', 'and it is the open one');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'my_app_other_count'), '0', 'somebody who has never applied gets no rows, not an error');

-- 5. my_roles()
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'roles_member_artist'), 'false', 'a member is not an artist');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'roles_member_status'), 'pending', 'and carries their application status in the same row');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'roles_artist'), 'true', 'an artist is one');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'roles_manager_is_manager'), 'true', 'a manager is a manager');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'roles_manager_is_admin'), 'false', 'and is not an admin');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'roles_admin_is_manager'), 'true', 'an ADMIN reads as a manager too, which is what draws their screens');

-- 6. list_pending_applications()
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'pending_list_count'), '4', 'the manager queue holds the four open applications');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'pending_list_name'), 'Twelve Applicant', 'and names the applicant');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'pending_list_no_email'), '42703', 'the queue has no email column at all');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'pending_list_member_refused'), 'P0026', 'a member cannot read the queue');

-- 7. decide_application()
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decide_member_refused'), 'P0026', 'a member cannot decide');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decide_own_refused'), 'P0043', 'a manager cannot decide their own application');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decide_approve'), 'approved', 'a manager approves');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decide_decline'), 'declined', 'and declines');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'artists_row_created'), '1', 'approving wrote public.artists with the applied name');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'artist_link_created'), '1', 'and 0016 trigger made the artist referral link in the same transaction');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decide_again'), 'P0041', 'a decided application cannot be decided twice');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decide_own_admin_ok'), 'approved', 'an admin MAY decide their own');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decide_name_taken'), 'P0042', 'a name taken since the application was made is caught at the decision');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'reapply_after_decline'), 'ok', 'a declined applicant may open a new application');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decide_approve_email'), 't12.second@example.edu', '0025: approving returns the APPLICANT''S address, not the decider''s');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'decide_decline_email'), 't12.spare@example.edu', 'and declining returns it too, because both outcomes get an email');

-- 8. set_manager() and set_admin()
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'set_manager_member_refused'), 'P0027', 'a member cannot change roles');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'set_manager_manager_refused'), 'P0027', 'and neither can a manager: the roster is admin-only');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'set_manager_ok_name'), 'Twelve Spare', 'an admin promotes by email, trimmed and case-insensitive');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'set_manager_ok_flag'), 'true', 'and the flag comes back set');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'set_manager_unknown_email'), 'P0045', 'an address nobody holds is refused');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'set_manager_no_profile_email'), 'P0045', 'and so is a signed-up address with no profile');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'set_manager_invalid_email'), 'P0029', 'a string that is not an address is refused before the lookup');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'set_admin_ok'), 'true', 'an admin makes another admin');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'set_admin_demote_ok'), 'false', 'and may demote one while other admins remain');

-- 9. list_managers()
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'managers_has_fixture'), '1', 'the roster holds the manager');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'managers_email'), 't12.manager@example.edu', 'with the address set_manager is keyed by');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'managers_excludes_member'), '0', 'and nobody without a role');
insert into _tap (line) select is((select outcome from public._role_probe where case_name = 'managers_manager_refused'), 'P0027', 'a manager cannot read the roster');

insert into _tap (line) select * from finish();

-- The results. This raises on purpose: the message is the transcript, and the
-- exception aborts the transaction so nothing above is committed — including
-- every profile, artist, application and referral link created here.
do $$
begin
  raise exception E'\n%',
    (select string_agg(line, E'\n' order by n) from _tap);
end
$$;
