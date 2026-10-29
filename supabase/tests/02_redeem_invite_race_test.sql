-- pgTAP: double-spend race on a single invite code.
-- Run with:  supabase test db
--
-- Deliberately NOT wrapped in begin/rollback: the two racing sessions must see
-- committed fixtures, which an uncommitted test transaction would hide.
--
-- Requires the dblink extension. In `supabase start` the DB container can
-- connect to itself as postgres. If dblink cannot reach the database in your
-- environment, the equivalent manual check is in README.md ("Race check").

select plan(3);

create extension if not exists dblink with schema extensions;

-- Clean slate from any previous failed run.
delete from public.profiles
  where id in ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
               'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
delete from public.invites where code = 'OHUN-RACE';
delete from auth.users
  where id in ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
               'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'authenticated', 'authenticated', 'race.a@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
   'authenticated', 'authenticated', 'race.b@example.edu', '',
   now(), now(), now());

insert into public.invites (code) values ('OHUN-RACE');

-- Reports success or the SQLSTATE/message instead of raising, so a loser does
-- not abort the collecting session.
create or replace function public.test_try_redeem(p_code text)
returns text
language plpgsql
as $fn$
begin
  perform public.redeem_invite(p_code);
  return 'ok';
exception
  when others then
    return sqlstate || ':' || sqlerrm;
end;
$fn$;

select dblink_connect('race_a', format('dbname=%s', current_database()));
select dblink_connect('race_b', format('dbname=%s', current_database()));

select dblink_exec('race_a', $cmd$
  set request.jwt.claims =
    '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}'
$cmd$);

select dblink_exec('race_b', $cmd$
  set request.jwt.claims =
    '{"sub":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","role":"authenticated"}'
$cmd$);

-- Fire both without waiting for either, then collect.
select dblink_send_query('race_a', 'select public.test_try_redeem(''OHUN-RACE'')');
select dblink_send_query('race_b', 'select public.test_try_redeem(''OHUN-RACE'')');

create temp table race_outcome (who text, status text);

insert into race_outcome
select 'a', status from dblink_get_result('race_a') as t(status text);

insert into race_outcome
select 'b', status from dblink_get_result('race_b') as t(status text);

select is(
  (select count(*)::int from race_outcome where status = 'ok'),
  1,
  'exactly one caller wins the code'
);

select is(
  (select count(*)::int from race_outcome where status like '%invite_already_used%'),
  1,
  'the losing caller gets invite_already_used'
);

select is(
  (select count(*)::int from public.profiles
    where id in ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
                 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb')),
  1,
  'only the winner is onboarded'
);

select * from finish();

-- Cleanup (no rollback available here).
select dblink_disconnect('race_a');
select dblink_disconnect('race_b');
drop function if exists public.test_try_redeem(text);
delete from public.profiles
  where id in ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
               'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
delete from public.invites where code = 'OHUN-RACE';
delete from auth.users
  where id in ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
               'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
