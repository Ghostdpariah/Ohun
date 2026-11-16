-- pgTAP: 0032, the cleanup and the schedule.
--
-- Run it AFTER 0032 is applied, as `begin;` plus this file, in the SQL editor
-- with "Run without RLS". It ends by raising on purpose, which prints the report
-- and rolls everything back (docs/WORKFLOW.md). Test 07 was trimmed at the same
-- time, because it exercised functions this migration drops.
--
-- What it proves
--   * redeem_invite() and invite_is_redeemable() treat a code whose creator is
--     SUSPENDED as unavailable, and say so the way a spent code does (false, and
--     P0003), without claiming the code or creating the member; a live
--     creator's code and a bootstrap code (no creator) still work; the other
--     refusals are unchanged (spent P0003, unknown P0002, already a member
--     P0004); lifting the suspension makes the code work again; suspending a
--     creator after the fact does not undo a member their code made.
--   * cleanup_rate_limit_rows() deletes old signup_attempts rows and keeps recent
--     ones, and neither app role can call it.
--   * the pg_cron job exists, is active, runs nightly at 03:00 UTC and calls it.
--   * profiles has no photo_path or photo_visibility, set_my_photo() and
--     clear_my_photo() are gone with their CHECKs and column privileges, and the
--     columns that must survive (photo_url, and the grants a member needs) did.
--
-- Not covered
--   * That the job actually RUNS at 03:00. One transaction cannot wait for a
--     clock. After applying, `select * from cron.job_run_details order by
--     start_time desc limit 5;` shows the first run the next morning.
--   * That the app no longer selects the dropped columns: that is the build, and
--     the app commit has to be deployed BEFORE 0032 is applied.
--   * The cron cases fail with 42P01 (relation cron.job does not exist) if
--     pg_cron is not installed; the report names the case.
--
-- Plan: 34.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(34);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   O1  a member who created C1 and is SUSPENDED
--   O2  a member who created C2 and is not
--   R1 to R5  signed in, no profile: they try to redeem
--   C3  a bootstrap code with no creator
-- ---------------------------------------------------------------------------
delete from public.invites where code in ('OHUN-SUSP-2222-AAAA', 'OHUN-LIVE-3333-BBBB', 'OHUN-BOOT-4444-CCCC', 'OHUN-NONE-9999-ZZZZ');

delete from public.referral_links
 where owner_id in (
   '19a00001-0000-0000-0000-000000000001',
   '19a00002-0000-0000-0000-000000000002',
   '19a00003-0000-0000-0000-000000000003',
   '19a00004-0000-0000-0000-000000000004',
   '19a00005-0000-0000-0000-000000000005',
   '19a00006-0000-0000-0000-000000000006',
   '19a00007-0000-0000-0000-000000000007'
 );

delete from auth.users
 where id in (
   '19a00001-0000-0000-0000-000000000001',
   '19a00002-0000-0000-0000-000000000002',
   '19a00003-0000-0000-0000-000000000003',
   '19a00004-0000-0000-0000-000000000004',
   '19a00005-0000-0000-0000-000000000005',
   '19a00006-0000-0000-0000-000000000006',
   '19a00007-0000-0000-0000-000000000007'
 );

delete from public.signup_attempts where key_hash in ('1111111111111111111111111111111111111111111111111111111111111111', '2222222222222222222222222222222222222222222222222222222222222222', '3333333333333333333333333333333333333333333333333333333333333333');

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '19a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't19.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '19a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't19.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '19a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't19.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '19a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't19.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '19a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't19.5@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '19a00006-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 't19.6@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '19a00007-0000-0000-0000-000000000007', 'authenticated', 'authenticated', 't19.7@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, is_admin, suspended_at)
values
  ('19a00001-0000-0000-0000-000000000001', 'T19 Suspended Owner', true, array[]::text[], '{}'::text[], false, false, now()),
  ('19a00002-0000-0000-0000-000000000002', 'T19 Live Owner', true, array[]::text[], '{}'::text[], false, false, null);

insert into public.invites (code, created_by, is_bootstrap)
values ('OHUN-SUSP-2222-AAAA', '19a00001-0000-0000-0000-000000000001', false), ('OHUN-LIVE-3333-BBBB', '19a00002-0000-0000-0000-000000000002', false), ('OHUN-BOOT-4444-CCCC', null, true);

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
    -- ASSERT_FAILURE is excluded from OTHERS. Nothing in 0029 raises P0004,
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


-- invite_is_redeemable(): a suspended creator's code reads as not redeemable, like a spent or unknown one
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe_value('pf_suspended', $sql$
  select public.invite_is_redeemable('OHUN-SUSP-2222-AAAA')
$sql$);
select public._probe_value('pf_live', $sql$
  select public.invite_is_redeemable('OHUN-LIVE-3333-BBBB')
$sql$);
select public._probe_value('pf_boot', $sql$
  select public.invite_is_redeemable('OHUN-BOOT-4444-CCCC')
$sql$);
select public._probe_value('pf_unknown', $sql$
  select public.invite_is_redeemable('OHUN-NONE-9999-ZZZZ')
$sql$);

-- redeem_invite(): R1 tries the suspended creator's code
set local request.jwt.claims =
  '{"sub":"19a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rd_suspended', $sql$
  select public.redeem_invite('OHUN-SUSP-2222-AAAA')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'c1_untouched', coalesce((select (used_at is null and used_by is null)::text from public.invites where code = 'OHUN-SUSP-2222-AAAA')::text, '<null>');
insert into public._fixture (k, v)
select 'r1_no_profile', coalesce((select count(*) from public.profiles where id = '19a00003-0000-0000-0000-000000000003')::text, '<null>');

-- R2 redeems the live creator's code
set local request.jwt.claims =
  '{"sub":"19a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rd_live', $sql$
  select public.redeem_invite('OHUN-LIVE-3333-BBBB')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'r2_profile', coalesce((select count(*) from public.profiles where id = '19a00004-0000-0000-0000-000000000004')::text, '<null>');
insert into public._fixture (k, v)
select 'r2_invited_by_o2', coalesce((select (invited_by = '19a00002-0000-0000-0000-000000000002')::text from public.profiles where id = '19a00004-0000-0000-0000-000000000004')::text, '<null>');
insert into public._fixture (k, v)
select 'c2_spent_by_r2', coalesce((select (used_by = '19a00004-0000-0000-0000-000000000004')::text from public.invites where code = 'OHUN-LIVE-3333-BBBB')::text, '<null>');

-- R3 redeems the bootstrap code, which has no creator
set local request.jwt.claims =
  '{"sub":"19a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rd_boot', $sql$
  select public.redeem_invite('OHUN-BOOT-4444-CCCC')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'r3_invited_by_null', coalesce((select (invited_by is null)::text from public.profiles where id = '19a00005-0000-0000-0000-000000000005')::text, '<null>');

-- The other refusals are unchanged
set local request.jwt.claims =
  '{"sub":"19a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rd_spent', $sql$
  select public.redeem_invite('OHUN-LIVE-3333-BBBB')
$sql$);
select public._probe('rd_unknown', $sql$
  select public.redeem_invite('OHUN-NONE-9999-ZZZZ')
$sql$);
set local request.jwt.claims =
  '{"sub":"19a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rd_already_member', $sql$
  select public.redeem_invite('OHUN-BOOT-4444-CCCC')
$sql$);

-- Lift the suspension: the same code works again
reset role;
update public.profiles set suspended_at = null where id = '19a00001-0000-0000-0000-000000000001';
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe_value('pf_lifted', $sql$
  select public.invite_is_redeemable('OHUN-SUSP-2222-AAAA')
$sql$);
set local request.jwt.claims =
  '{"sub":"19a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('rd_lifted', $sql$
  select public.redeem_invite('OHUN-SUSP-2222-AAAA')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'r5_invited_by_o1', coalesce((select (invited_by = '19a00001-0000-0000-0000-000000000001')::text from public.profiles where id = '19a00007-0000-0000-0000-000000000007')::text, '<null>');

-- Suspending the creator AFTER the code was used does not undo the member it made
update public.profiles set suspended_at = now() where id = '19a00001-0000-0000-0000-000000000001';
insert into public._fixture (k, v)
select 'r5_still_member', coalesce((select count(*) from public.profiles where id = '19a00007-0000-0000-0000-000000000007')::text, '<null>');

-- cleanup_rate_limit_rows() removes old digests and keeps recent ones
insert into public.signup_attempts (bucket, key_hash, window_start, attempts)
values ('ip', '1111111111111111111111111111111111111111111111111111111111111111', now() - interval '2 days', 3),
       ('ip', '2222222222222222222222222222222222222222222222222222222222222222', now(), 1),
       ('email', '3333333333333333333333333333333333333333333333333333333333333333', now() - interval '30 hours', 1);
insert into public._fixture (k, v)
select 'cleanup_returned_enough', coalesce((select (public.cleanup_rate_limit_rows() >= 2)::text)::text, '<null>');
insert into public._fixture (k, v)
select 'old_digests_left', coalesce((select count(*) from public.signup_attempts where key_hash in ('1111111111111111111111111111111111111111111111111111111111111111', '3333333333333333333333333333333333333333333333333333333333333333'))::text, '<null>');
insert into public._fixture (k, v)
select 'recent_digest_left', coalesce((select count(*) from public.signup_attempts where key_hash = '2222222222222222222222222222222222222222222222222222222222222222')::text, '<null>');

-- The schedule (needs pg_cron, which 0032 creates)
select public._probe_value('cron_count', $sql$
  select count(*) from cron.job where jobname = 'cleanup-rate-limit'
$sql$);
select public._probe_value('cron_schedule', $sql$
  select schedule from cron.job where jobname = 'cleanup-rate-limit'
$sql$);
select public._probe_value('cron_command', $sql$
  select command from cron.job where jobname = 'cleanup-rate-limit'
$sql$);
select public._probe_value('cron_active', $sql$
  select active::text from cron.job where jobname = 'cleanup-rate-limit'
$sql$);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'pf_suspended'),
  'false',
  'the pre-check says a suspended creator''s code is not redeemable'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'pf_live'),
  'true',
  '...and a live creator''s code is'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'pf_boot'),
  'true',
  '...and a bootstrap code, which has no creator, is'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'pf_unknown'),
  'false',
  '...and an unknown code is not'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rd_suspended'),
  'P0003',
  'redeeming a suspended creator''s code is refused as already used, which is what a spent code says'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'c1_untouched'),
  'true',
  '...and the refused code was never claimed'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'r1_no_profile'),
  '0',
  '...and the caller did not become a member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rd_live'),
  'ok',
  'redeeming a live creator''s code works'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'r2_profile'),
  '1',
  '...and creates the profile'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'r2_invited_by_o2'),
  'true',
  '...invited by the code''s creator'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'c2_spent_by_r2'),
  'true',
  '...and spends the code'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rd_boot'),
  'ok',
  'redeeming a bootstrap code works'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'r3_invited_by_null'),
  'true',
  '...with nobody recorded as the inviter'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rd_spent'),
  'P0003',
  'a spent code is still refused as already used'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rd_unknown'),
  'P0002',
  'an unknown code is still refused as not found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rd_already_member'),
  'P0004',
  'a member redeeming again is still already_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'pf_lifted'),
  'true',
  'lifting the suspension makes the creator''s code redeemable again'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rd_lifted'),
  'ok',
  '...and it can be redeemed'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'r5_invited_by_o1'),
  'true',
  '...invited by its creator'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'r5_still_member'),
  '1',
  'suspending a creator afterwards does not undo a member their code made'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'cleanup_returned_enough'),
  'true',
  'cleanup_rate_limit_rows() reports at least the two old rows it removed'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'old_digests_left'),
  '0',
  '...and both old digests are gone'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'recent_digest_left'),
  '1',
  '...and the recent one is kept'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cron_count'),
  '1',
  'pg_cron has one job called cleanup-rate-limit'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cron_schedule'),
  '0 3 * * *',
  '...nightly at 03:00 UTC'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cron_command'),
  'select public.cleanup_rate_limit_rows()',
  '...running the clean-up function'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cron_active'),
  'true',
  '...and it is active'
);

insert into _tap (line)
select is(
  (((has_function_privilege('anon', 'public.cleanup_rate_limit_rows(interval)', 'execute')::text || ',' || has_function_privilege('authenticated', 'public.cleanup_rate_limit_rows(interval)', 'execute')::text)))::text,
  'false,false',
  'neither app role can call the clean-up'
);

insert into _tap (line)
select is(
  (((select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name in ('photo_path', 'photo_visibility'))))::text,
  '0',
  'profiles has neither photo_path nor photo_visibility any more'
);

insert into _tap (line)
select is(
  (((select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'photo_url')))::text,
  '1',
  '...and photo_url, which 0032 does not touch, is still there'
);

insert into _tap (line)
select is(
  (((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname in ('set_my_photo', 'clear_my_photo'))))::text,
  '0',
  'set_my_photo and clear_my_photo are gone'
);

insert into _tap (line)
select is(
  (((select count(*) from pg_constraint where conrelid = 'public.profiles'::regclass and conname in ('profiles_photo_path_shape', 'profiles_photo_visibility'))))::text,
  '0',
  'the CHECKs that hung off the two columns went with them'
);

insert into _tap (line)
select is(
  (((select count(*) from information_schema.column_privileges where table_schema = 'public' and table_name = 'profiles' and column_name in ('photo_path', 'photo_visibility'))))::text,
  '0',
  'no column privilege is left on either'
);

insert into _tap (line)
select is(
  (((has_column_privilege('authenticated', 'public.profiles', 'display_name', 'update')::text || ',' || has_column_privilege('authenticated', 'public.profiles', 'whatsapp', 'update')::text || ',' || has_column_privilege('authenticated', 'public.profiles', 'is_admin', 'update')::text)))::text,
  'true,true,false',
  'the surviving column grants are intact: a member can still edit their name and handles and still cannot touch is_admin'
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
