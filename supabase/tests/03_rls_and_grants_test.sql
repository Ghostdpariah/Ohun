-- pgTAP: RLS and privilege boundaries.
--
-- MUST run inside a transaction, because it uses SET LOCAL ROLE:
--
--   begin;
--   <paste this whole file>
--
-- Running it outside a transaction silently loses the role switch and every
-- assertion below would pass for the wrong reason, so the leading `begin;` is
-- not optional. You do not type a closing half. The file ends the way tests
-- 04-17 do: every assertion appends its line to a temp table, and the LAST
-- statement raises an exception carrying the whole transcript, which aborts the
-- transaction and discards the probe harness and every fixture. The editor shows
-- that as a red error whose text is the report; every line should start `ok`,
-- and a line starting `not ok` is a failure.
--
-- It used to end with `rollback;`, and the editor then showed only "Success" and
-- hid every ok / not ok line, so it never gave a readable result.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(17);

-- ---------------------------------------------------------------------------
-- Fixtures: two members (A, B) and one signed-in user with no profile (C).
-- ---------------------------------------------------------------------------
delete from public.invites where code = 'OHUN-AAAA-AAAA-AAAA';

delete from auth.users
where id in (
  'aaaaaaaa-0000-0000-0000-000000000001',
  'bbbbbbbb-0000-0000-0000-000000000002',
  'cccccccc-0000-0000-0000-000000000003'
);

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   'aaaaaaaa-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 'member.a@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   'bbbbbbbb-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 'member.b@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   'cccccccc-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'outsider.c@example.edu', '',
   now(), now(), now());

insert into public.profiles (id, display_name)
values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Member A'),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'Member B');

-- A owns one code; B owns none.
insert into public.invites (code, created_by)
values ('OHUN-AAAA-AAAA-AAAA', 'aaaaaaaa-0000-0000-0000-000000000001');

-- ---------------------------------------------------------------------------
-- Probe harness. Runs a statement as the *current* role and records either
-- 'ok' or the SQLSTATE, so a denied statement does not abort the test
-- transaction. Kept in public because anon has no business in pg_temp here.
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
    -- ASSERT_FAILURE is not covered by OTHERS: OTHERS deliberately excludes it
    -- and QUERY_CANCELED. P0004 is ASSERT_FAILURE's SQLSTATE, and the product
    -- raises P0004 for deliberate refusals, so a probe expecting one would
    -- escape the handler and abort the script. Body identical on purpose.
    when assert_failure then
      insert into public._role_probe (case_name, outcome) values (p_case, sqlstate);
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
    -- ASSERT_FAILURE is not covered by OTHERS: OTHERS deliberately excludes it
    -- and QUERY_CANCELED. P0004 is ASSERT_FAILURE's SQLSTATE, and the product
    -- raises P0004 for deliberate refusals, so a probe expecting one would
    -- escape the handler and abort the script. Body identical on purpose.
    when assert_failure then
      insert into public._role_probe (case_name, outcome) values (p_case, sqlstate);
    when others then
      insert into public._role_probe (case_name, outcome) values (p_case, sqlstate);
  end;
end;
$$;

grant execute on function public._probe(text, text) to anon, authenticated;
grant execute on function public._probe_count(text, text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- anon
-- ---------------------------------------------------------------------------
set local role anon;

select public._probe('anon_invites', 'select 1 from public.invites');
select public._probe('anon_profiles', 'select 1 from public.profiles');
select public._probe('anon_attempts', 'select 1 from public.signup_attempts');
select public._probe('anon_generate', 'select public.generate_invite_code()');
select public._probe('anon_cleanup', 'select public.cleanup_rate_limit_rows()');

reset role;

-- ---------------------------------------------------------------------------
-- authenticated, as member A
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}';

set local role authenticated;

select public._probe('auth_attempts', 'select 1 from public.signup_attempts');
select public._probe('auth_generate', 'select public.generate_invite_code()');
select public._probe('auth_cleanup', 'select public.cleanup_rate_limit_rows()');

select public._probe(
  'auth_set_admin',
  $sql$
    update public.profiles
       set is_admin = true
     where id = 'aaaaaaaa-0000-0000-0000-000000000001'
  $sql$
);

select public._probe(
  'auth_set_invited_by',
  $sql$
    update public.profiles
       set invited_by = 'bbbbbbbb-0000-0000-0000-000000000002'
     where id = 'aaaaaaaa-0000-0000-0000-000000000001'
  $sql$
);

-- photo_url is revoked in 0006 until M3 re-grants it with a storage-path check.
select public._probe(
  'auth_set_photo_url',
  $sql$
    update public.profiles
       set photo_url = 'https://example.com/tracker.gif'
     where id = 'aaaaaaaa-0000-0000-0000-000000000001'
  $sql$
);

-- A nested array must not slip past the cardinality bound.
select public._probe(
  'auth_two_dimensional_genres',
  $sql$
    update public.profiles
       set genres = '{{Afrobeats}}'::text[]
     where id = 'aaaaaaaa-0000-0000-0000-000000000001'
  $sql$
);

-- Only three slots exist.
select public._probe(
  'auth_position_four',
  $sql$
    insert into public.pinned_songs (user_id, position, title, artist)
    values (
      'aaaaaaaa-0000-0000-0000-000000000001', 4, 'Fourth song', 'Nobody'
    )
  $sql$
);

select public._probe_count(
  'auth_own_invites',
  'select 1 from public.invites where created_by = ''aaaaaaaa-0000-0000-0000-000000000001'''
);

select public._probe(
  'auth_is_member',
  'select public.is_member()'
);

reset role;

-- ---------------------------------------------------------------------------
-- authenticated, as B (a different member: must not see A's invites)
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"bbbbbbbb-0000-0000-0000-000000000002","role":"authenticated"}';

set local role authenticated;

select public._probe_count('auth_other_invites', 'select 1 from public.invites');

reset role;

-- ---------------------------------------------------------------------------
-- authenticated, as C (signed in, no profile)
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"cccccccc-0000-0000-0000-000000000003","role":"authenticated"}';

set local role authenticated;

select public._probe_count(
  'outsider_is_member',
  'select 1 where public.is_member()'
);

reset role;

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_invites'),
  '42501',
  'anon cannot select from invites'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_profiles'),
  '42501',
  'anon cannot select from profiles'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_attempts'),
  '42501',
  'anon cannot read signup_attempts'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_generate'),
  '42501',
  'anon cannot call generate_invite_code'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'anon_cleanup'),
  '42501',
  'anon cannot call cleanup_rate_limit_rows'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_attempts'),
  '42501',
  'authenticated cannot read signup_attempts'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_generate'),
  '42501',
  'authenticated cannot call generate_invite_code'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_cleanup'),
  '42501',
  'authenticated cannot call cleanup_rate_limit_rows'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_set_admin'),
  '42501',
  'a user cannot set is_admin on their own profile'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_set_invited_by'),
  '42501',
  'a user cannot set invited_by on their own profile'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_set_photo_url'),
  '42501',
  'a user cannot set photo_url on their own profile'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_two_dimensional_genres'),
  '23514',
  'a two-dimensional genres array is rejected'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_position_four'),
  '23514',
  'a fourth pinned-song position is rejected'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_own_invites'),
  '1',
  'a user sees the invite they created'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_other_invites'),
  '0',
  'a user cannot see another user''s invites'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'auth_is_member'),
  'ok',
  'is_member() is callable by a member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'outsider_is_member'),
  '0',
  'is_member() returns false for a signed-in user with no profile'
);

insert into _tap (line)
select * from finish();

-- Cleanup for runners that do not wrap in a transaction. Kept even though the
-- raise below aborts the transaction and would discard all three: if the leading
-- `begin;` was somehow missed, these drops are the only thing standing between a
-- probe harness and the public schema.
drop table if exists public._role_probe;
drop function if exists public._probe(text, text);
drop function if exists public._probe_count(text, text);

-- The results. This raises on purpose: the message is the transcript, and the
-- exception aborts the transaction, which discards the probe harness and every
-- fixture. Nothing here is meant to survive, and SET LOCAL ROLE is undone with
-- the transaction.
do $$
begin
  raise exception E'\n%',
    (select string_agg(line, E'\n' order by n) from _tap);
end
$$;
