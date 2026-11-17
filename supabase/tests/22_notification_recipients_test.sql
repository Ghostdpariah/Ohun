-- pgTAP: 0035, who is told when an application or a report arrives.
--
-- Run it AFTER 0035 is applied, as `begin;` plus this file, in the SQL editor
-- with "Run without RLS". It ends by raising on purpose, which prints the report
-- and rolls everything back (docs/WORKFLOW.md). NOTHING IT DOES SURVIVES, including
-- the key hash it writes: it replaces private.notify_key inside the transaction
-- and the rollback puts the real one back.
--
-- What it proves
--   * the recipients are every manager and admin who has not been switched off,
--     by default, and NOT an ordinary member, a suspended manager, or a manager
--     who is switched off; a person with no row is on.
--   * the function answers only with the key: a wrong key, an empty key, a null
--     key, the key in the wrong case and the stored HASH (what a database dump
--     contains) are all refused with notify_key_invalid (P0069); a signed-in
--     visitor with no profile and a suspended member get not_a_member (P0031);
--     signed out is refused outright.
--   * it returns the email column and nothing else.
--   * only an admin can turn the switch on or off (a manager and a member get
--     admin_only), by a case-insensitive email with spaces ignored; null means on;
--     an ordinary member has no switch (not_on_team, P0070); an unknown address is
--     no_such_member and a malformed one is invalid_email; an admin may switch
--     themselves off; turning off twice is fine.
--   * list_managers() now says who is switched on, is still admin-only, and
--     kept its grants.
--   * neither table has a client grant, both have RLS on, the key hash must be 64
--     lowercase hex characters, there can only be one key row, and deleting a
--     person deletes their switch.
--
-- Not covered
--   * That the email is SENT. That is the app side, after this is approved.
--   * The fallback to APPLICATIONS_NOTIFY_EMAIL. Also app side.
--   * Other managers and admins that already exist in the database: every
--     recipient assertion is filtered to this test's own addresses (t22.N@example.edu).
--
-- Plan: 35.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(35);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   1  A  an ADMIN
--   2  M  a MANAGER
--   3  O  a manager who is switched OFF
--   4  S  a manager who is SUSPENDED
--   5  P  an ordinary member (the applicant or the reporter)
--   6  N  signed in with NO profile
-- ---------------------------------------------------------------------------
delete from auth.users where id in ('22a00001-0000-0000-0000-000000000001', '22a00002-0000-0000-0000-000000000002', '22a00003-0000-0000-0000-000000000003', '22a00004-0000-0000-0000-000000000004', '22a00005-0000-0000-0000-000000000005', '22a00006-0000-0000-0000-000000000006');

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '22a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't22.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '22a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't22.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '22a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't22.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '22a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't22.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '22a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't22.5@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '22a00006-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 't22.6@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, is_admin, suspended_at)
values
  ('22a00001-0000-0000-0000-000000000001', 'T22 Admin', true, array[]::text[], '{}'::text[], false, true, null),
  ('22a00002-0000-0000-0000-000000000002', 'T22 Manager', true, array[]::text[], '{}'::text[], true, false, null),
  ('22a00003-0000-0000-0000-000000000003', 'T22 Manager Off', true, array[]::text[], '{}'::text[], true, false, null),
  ('22a00004-0000-0000-0000-000000000004', 'T22 Manager Suspended', true, array[]::text[], '{}'::text[], true, false, now()),
  ('22a00005-0000-0000-0000-000000000005', 'T22 Member', true, array[]::text[], '{}'::text[], false, false, null);

-- O is switched off. Everybody else has no row, which means on.
insert into public.notification_opt_outs (user_id) values ('22a00003-0000-0000-0000-000000000003');

-- The key. The plaintext is in this file only; the database stores the hash.
insert into private.notify_key (singleton, key_hash)
values (true, encode(sha256(convert_to('t22-not-a-real-key', 'UTF8')), 'hex'))
on conflict (singleton) do update
  set key_hash = excluded.key_hash, updated_at = now();


create table public._fixture (k text primary key, v text not null);

grant select on public._fixture to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04, 09, 11, 12, 13 and 14.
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
    -- ASSERT_FAILURE is excluded from OTHERS. Nothing here raises P0004,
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

set local request.jwt.claims =
  '{"sub":"22a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('rec_default', $sql$
  select coalesce(string_agg(r.email, ',' order by r.email), '<none>') from public.notification_recipients('t22-not-a-real-key') r where r.email like 't22.%@example.edu'
$sql$);
select public._probe('rec_wrong', $sql$
  select * from public.notification_recipients('nope')
$sql$);
select public._probe('rec_null', $sql$
  select * from public.notification_recipients(null)
$sql$);
select public._probe('rec_empty', $sql$
  select * from public.notification_recipients('')
$sql$);
select public._probe('rec_case', $sql$
  select * from public.notification_recipients('T22-NOT-A-REAL-KEY')
$sql$);
select public._probe('rec_hash', $sql$
  select * from public.notification_recipients(encode(sha256(convert_to('t22-not-a-real-key', 'UTF8')), 'hex'))
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rec_no_profile', $sql$
  select * from public.notification_recipients('t22-not-a-real-key')
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rec_suspended', $sql$
  select * from public.notification_recipients('t22-not-a-real-key')
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('rec_anon', $sql$
  select * from public.notification_recipients('t22-not-a-real-key')
$sql$);
select public._probe('smn_as_anon', $sql$
  select * from public.set_manager_notifications('t22.2@example.edu', false)
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('smn_off', $sql$
  select s.notifications::text from public.set_manager_notifications('  T22.2@Example.EDU ', false) s
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('rec_after_off', $sql$
  select coalesce(string_agg(r.email, ',' order by r.email), '<none>') from public.notification_recipients('t22-not-a-real-key') r where r.email like 't22.%@example.edu'
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('smn_off_again', $sql$
  select s.notifications::text from public.set_manager_notifications('t22.2@example.edu', false) s
$sql$);
select public._probe_value('smn_null_on', $sql$
  select s.notifications::text from public.set_manager_notifications('t22.2@example.edu', null) s
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('rec_after_on', $sql$
  select coalesce(string_agg(r.email, ',' order by r.email), '<none>') from public.notification_recipients('t22-not-a-real-key') r where r.email like 't22.%@example.edu'
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('smn_self_off', $sql$
  select s.notifications::text from public.set_manager_notifications('t22.1@example.edu', false) s
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('rec_after_self_off', $sql$
  select coalesce(string_agg(r.email, ',' order by r.email), '<none>') from public.notification_recipients('t22-not-a-real-key') r where r.email like 't22.%@example.edu'
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('smn_self_on', $sql$
  select s.notifications::text from public.set_manager_notifications('t22.1@example.edu', true) s
$sql$);
select public._probe('smn_plain_member', $sql$
  select * from public.set_manager_notifications('t22.5@example.edu', false)
$sql$);
select public._probe('smn_unknown', $sql$
  select * from public.set_manager_notifications('t22.nobody@example.edu', false)
$sql$);
select public._probe('smn_bad_email', $sql$
  select * from public.set_manager_notifications('not an email', false)
$sql$);
select public._probe('smn_null_email', $sql$
  select * from public.set_manager_notifications(null, false)
$sql$);
select public._probe_value('lm_notifications', $sql$
  select string_agg(l.email || '=' || l.notifications::text, ',' order by l.email) from public.list_managers() l where l.email like 't22.%@example.edu'
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00002-0000-0000-0000-000000000002","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('smn_as_manager', $sql$
  select * from public.set_manager_notifications('t22.3@example.edu', true)
$sql$);
select public._probe('lm_as_manager', $sql$
  select * from public.list_managers()
$sql$);
set local request.jwt.claims =
  '{"sub":"22a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('smn_as_member', $sql$
  select * from public.set_manager_notifications('t22.3@example.edu', true)
$sql$);
reset role;
select public._probe('key_bad_shape', $sql$
  update private.notify_key set key_hash = 'short'
$sql$);
select public._probe('key_not_singleton', $sql$
  insert into private.notify_key (singleton, key_hash) values (false, repeat('a', 64))
$sql$);
reset role;
insert into public._fixture (k, v)
select 'optout_before', coalesce((select count(*) from public.notification_opt_outs where user_id = '22a00003-0000-0000-0000-000000000003')::text, '<null>');
delete from auth.users where id = '22a00003-0000-0000-0000-000000000003';
reset role;
insert into public._fixture (k, v)
select 'optout_after', coalesce((select count(*) from public.notification_opt_outs where user_id = '22a00003-0000-0000-0000-000000000003')::text, '<null>');

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_default'),
  't22.1@example.edu,t22.2@example.edu',
  'the recipients are the admin and the manager: not the member, not the suspended manager, not the switched-off manager'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_wrong'),
  'P0069',
  'a wrong key is refused with notify_key_invalid'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_null'),
  'P0069',
  'a null key is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_empty'),
  'P0069',
  'an empty key is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_case'),
  'P0069',
  'the key in the wrong case is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_hash'),
  'P0069',
  'the stored hash is not the key: a database dump cannot be used to read the addresses'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_no_profile'),
  'P0031',
  'signed in with no profile: not_a_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_suspended'),
  'P0031',
  'a suspended member: not_a_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_anon'),
  '42501',
  'signed out: no execute privilege at all'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_as_anon'),
  '42501',
  'set_manager_notifications() is refused to a signed-out caller'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_off'),
  'false',
  'an admin can switch a manager off, by an email in any case with spaces around it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_after_off'),
  't22.1@example.edu',
  'a manager who is switched off is no longer a recipient'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_off_again'),
  'false',
  'switching off twice is fine'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_null_on'),
  'true',
  'a null value means on'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_after_on'),
  't22.1@example.edu,t22.2@example.edu',
  'switching back on makes them a recipient again'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_self_off'),
  'false',
  'an admin may switch themselves off'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rec_after_self_off'),
  't22.2@example.edu',
  'and then they are not a recipient'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_self_on'),
  'true',
  'and may switch themselves back on'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_plain_member'),
  'P0070',
  'an ordinary member has no switch: not_on_team'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_unknown'),
  'P0045',
  'an address with no account: no_such_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_bad_email'),
  'P0029',
  'a malformed address: invalid_email'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_null_email'),
  'P0029',
  'a null address: invalid_email'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'lm_notifications'),
  't22.1@example.edu=true,t22.2@example.edu=true,t22.3@example.edu=false,t22.4@example.edu=true',
  'list_managers() shows the switch for every role holder (and not the ordinary member)'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_as_manager'),
  'P0027',
  'a manager cannot set the switch: admin_only'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'lm_as_manager'),
  'P0027',
  'list_managers() is still admin-only'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'smn_as_member'),
  'P0027',
  'an ordinary member cannot set the switch'
);

insert into _tap (line)
select is(
  ((select pg_get_function_result('public.notification_recipients(text)'::regprocedure)))::text,
  'TABLE(email text)',
  'notification_recipients() returns the email column and nothing else'
);

insert into _tap (line)
select is(
  ((select pg_get_function_result('public.list_managers()'::regprocedure)))::text,
  'TABLE(display_name text, email text, is_manager boolean, is_admin boolean, notifications boolean)',
  'list_managers() gained exactly one column, notifications'
);

insert into _tap (line)
select is(
  ((select concat_ws(',', has_function_privilege('anon', 'public.notification_recipients(text)', 'execute')::text, has_function_privilege('authenticated', 'public.notification_recipients(text)', 'execute')::text, has_function_privilege('anon', 'public.set_manager_notifications(text, boolean)', 'execute')::text, has_function_privilege('authenticated', 'public.set_manager_notifications(text, boolean)', 'execute')::text, has_function_privilege('anon', 'public.list_managers()', 'execute')::text, has_function_privilege('authenticated', 'public.list_managers()', 'execute')::text)))::text,
  'false,true,false,true,false,true',
  'the three functions are granted to authenticated and never to anon'
);

insert into _tap (line)
select is(
  ((select concat_ws(',', has_table_privilege('anon', 'public.notification_opt_outs', 'select,insert,update,delete,truncate,references,trigger')::text, has_table_privilege('authenticated', 'public.notification_opt_outs', 'select,insert,update,delete,truncate,references,trigger')::text, has_table_privilege('anon', 'private.notify_key', 'select,insert,update,delete,truncate,references,trigger')::text, has_table_privilege('authenticated', 'private.notify_key', 'select,insert,update,delete,truncate,references,trigger')::text)))::text,
  'false,false,false,false',
  'neither table has any client privilege'
);

insert into _tap (line)
select is(
  ((select concat_ws(',', (select relrowsecurity::text from pg_class where oid = 'public.notification_opt_outs'::regclass), (select relrowsecurity::text from pg_class where oid = 'private.notify_key'::regclass))))::text,
  'true,true',
  'row level security is on for both tables'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'key_bad_shape'),
  '23514',
  'the key hash must be 64 lowercase hex characters'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'key_not_singleton'),
  '23514',
  'there can be only one key row'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'optout_before'),
  '1',
  'the fixture switch row exists before the person is deleted'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'optout_after'),
  '0',
  'deleting a person deletes their switch'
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
