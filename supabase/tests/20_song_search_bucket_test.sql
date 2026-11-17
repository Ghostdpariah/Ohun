-- pgTAP: 0033, the song_search rate-limit bucket.
--
-- Run it AFTER 0033 is applied, as `begin;` plus this file, in the SQL editor
-- with "Run without RLS". It ends by raising on purpose, which prints the report
-- and rolls everything back (docs/WORKFLOW.md).
--
-- What it proves
--   * check_rate_limit('song_search', ...) counts per digest and refuses past the
--     limit by returning false (it does not raise), keeps counting after that,
--     and is independent of other digests and of other buckets for the same one.
--   * The five buckets that existed before (0003, 0020) still work.
--   * The guard is still closed: an unknown bucket, a different case, a digest
--     that is not hex and a window of zero each raise 22023.
--   * anon can still call it (the join page does so signed out), and PUBLIC still
--     cannot; the function is still SECURITY DEFINER with a pinned search_path.
--   * The table constraint was widened WITH the guard: it refuses an unknown
--     bucket (23514), accepts song_search, is the only check that mentions the
--     bucket, keeps its 0020 name and lists all six.
--   * The nightly clean-up (cleanup_rate_limit_rows) removes old song_search rows
--     and keeps recent ones.
--
-- Not covered
--   * The numbers (15 a minute) and the route that uses them: those are in the
--     app (src/lib/profile/constants.ts, src/app/api/song-search).
--   * Window rollover: a fixed window of a day is used so one transaction cannot
--     straddle a boundary; the arithmetic is unchanged from 0003.
--
-- Plan: 27.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(27);

-- Fixtures: three digests that cannot collide with a real HMAC (all one hex
-- digit), cleared first so a failed earlier run leaves nothing behind.
delete from public.signup_attempts
 where key_hash in (repeat('a', 64), repeat('b', 64), repeat('c', 64), repeat('d', 64));

create table public._fixture (k text primary key, v text not null);

grant select on public._fixture to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04, 09, 11 to 14 and 19.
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

-- as an authenticated member: the new bucket counts, and stops at the limit
set local request.jwt.claims =
  '{"sub":"20a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;

select public._probe_value('ss_1', $sql$
  select public.check_rate_limit('song_search', repeat('a', 64), 3, 86400)
$sql$);

select public._probe_value('ss_2', $sql$
  select public.check_rate_limit('song_search', repeat('a', 64), 3, 86400)
$sql$);

select public._probe_value('ss_3', $sql$
  select public.check_rate_limit('song_search', repeat('a', 64), 3, 86400)
$sql$);

select public._probe_value('ss_4', $sql$
  select public.check_rate_limit('song_search', repeat('a', 64), 3, 86400)
$sql$);

-- another key is another allowance

select public._probe_value('ss_k2', $sql$
  select public.check_rate_limit('song_search', repeat('b', 64), 3, 86400)
$sql$);

-- the same key in another bucket is another allowance too

select public._probe_value('ss_other_bucket', $sql$
  select public.check_rate_limit('join_ip', repeat('a', 64), 3, 86400)
$sql$);

-- every bucket that existed before still works

select public._probe_value('ob_ip', $sql$
  select public.check_rate_limit('ip', repeat('c', 64), 3, 86400)
$sql$);

select public._probe_value('ob_email', $sql$
  select public.check_rate_limit('email', repeat('c', 64), 3, 86400)
$sql$);

select public._probe_value('ob_join_ip', $sql$
  select public.check_rate_limit('join_ip', repeat('c', 64), 3, 86400)
$sql$);

select public._probe_value('ob_join_email', $sql$
  select public.check_rate_limit('join_email', repeat('c', 64), 3, 86400)
$sql$);

select public._probe_value('ob_join_miss', $sql$
  select public.check_rate_limit('join_miss', repeat('c', 64), 3, 86400)
$sql$);

-- the guard is still closed

select public._probe_value('bad_bucket', $sql$
  select public.check_rate_limit('song_searches', repeat('b', 64), 3, 86400)
$sql$);

select public._probe_value('bad_case', $sql$
  select public.check_rate_limit('Song_Search', repeat('b', 64), 3, 86400)
$sql$);

select public._probe_value('bad_digest', $sql$
  select public.check_rate_limit('song_search', 'not-a-digest', 3, 86400)
$sql$);

select public._probe_value('bad_window', $sql$
  select public.check_rate_limit('song_search', repeat('b', 64), 3, 0)
$sql$);

-- signed out: the grant to anon is unchanged, and it counts in its own row
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;

select public._probe_value('anon_ss', $sql$
  select public.check_rate_limit('song_search', repeat('c', 64), 3, 86400)
$sql$);

-- as the owner: the table constraint is widened with the guard, not instead of it
reset role;

select public._probe('ck_unknown', $sql$
  insert into public.signup_attempts (bucket, key_hash, window_start, attempts) values ('song_searches', repeat('d', 64), now() - interval '40 days', 1)
$sql$);

select public._probe('ck_known', $sql$
  insert into public.signup_attempts (bucket, key_hash, window_start, attempts) values ('song_search', repeat('d', 64), now() - interval '40 days', 1)
$sql$);

insert into public._fixture (k, v)
select 'k1_attempts', coalesce((select attempts::text from public.signup_attempts where bucket = 'song_search' and key_hash = repeat('a', 64)), '<null>');
-- the nightly clean-up is bucket-agnostic: an old song_search row goes, a recent one stays
insert into public.signup_attempts (bucket, key_hash, window_start, attempts)
values ('song_search', repeat('c', 64), now() - interval '2 days', 1);
insert into public._fixture (k, v)
select 'c_rows_before', (select count(*) from public.signup_attempts where bucket = 'song_search' and key_hash = repeat('c', 64))::text;
insert into public._fixture (k, v)
select 'cleanup_ran', (public.cleanup_rate_limit_rows() >= 2)::text;
insert into public._fixture (k, v)
select 'c_rows_after', (select count(*) from public.signup_attempts where bucket = 'song_search' and key_hash = repeat('c', 64))::text;
insert into public._fixture (k, v)
select 'd_rows_after', (select count(*) from public.signup_attempts where key_hash = repeat('d', 64))::text;

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'ss_1'))::text,
  'true',
  'the first song_search call is allowed'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'ss_2'))::text,
  'true',
  '...and the second'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'ss_3'))::text,
  'true',
  '...and the third, which is the limit'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'ss_4'))::text,
  'false',
  '...and the fourth is refused (the function says false, it does not raise)'
);

insert into _tap (line)
select is(
  ((select detail from public._role_probe where case_name = 'ss_1'))::text,
  'caller=20a00001-0000-0000-0000-000000000001',
  'the probes ran as the member the comments say'
);

insert into _tap (line)
select is(
  ((select f.v from public._fixture f where f.k = 'k1_attempts'))::text,
  '4',
  'the counter kept counting past the limit, so a refused call is still a row, not a free retry'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'ss_k2'))::text,
  'true',
  'another member''s digest has its own allowance'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'ss_other_bucket'))::text,
  'true',
  '...and the same digest in another bucket is counted separately from song_search'
);

insert into _tap (line)
select is(
  ((select string_agg(outcome, ',' order by case_name) from public._role_probe where case_name like 'ob\_%' escape '\'))::text,
  'true,true,true,true,true',
  'the five buckets that existed before (ip, email, join_ip, join_email, join_miss) all still work'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'bad_bucket'))::text,
  '22023',
  'a bucket that is not on the list is still refused by the guard'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'bad_case'))::text,
  '22023',
  '...the match is exact, so a different case is not the same bucket'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'bad_digest'))::text,
  '22023',
  'a key that is not a hex digest is still refused'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'bad_window'))::text,
  '22023',
  'a window of zero is still refused'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'anon_ss'))::text,
  'true',
  'signed out, song_search can be called (the grant to anon is unchanged)'
);

insert into _tap (line)
select is(
  ((select detail from public._role_probe where case_name = 'anon_ss'))::text,
  'caller=anon',
  '...and that probe really ran as anon'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'ck_unknown'))::text,
  '23514',
  'the table constraint refuses a bucket that is not on the list'
);

insert into _tap (line)
select is(
  ((select outcome from public._role_probe where case_name = 'ck_known'))::text,
  'ok',
  '...and accepts song_search'
);

insert into _tap (line)
select is(
  ((select count(*) from pg_constraint where conrelid = 'public.signup_attempts'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%bucket%'))::text,
  '1',
  'exactly one check mentions the bucket, so no older, narrower one is left behind'
);

insert into _tap (line)
select is(
  ((select conname from pg_constraint where conrelid = 'public.signup_attempts'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%bucket%'))::text,
  'signup_attempts_bucket_known',
  '...and it is the named one from 0020'
);

insert into _tap (line)
select is(
  ((select count(*) from unnest(array['ip','email','join_ip','join_email','join_miss','song_search']) n where (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.signup_attempts'::regclass and conname = 'signup_attempts_bucket_known') like '%''' || n || '''%'))::text,
  '6',
  '...listing all six names'
);

insert into _tap (line)
select is(
  ((select has_function_privilege('anon', 'public.check_rate_limit(text,text,integer,integer)', 'execute')::text || ',' || has_function_privilege('authenticated', 'public.check_rate_limit(text,text,integer,integer)', 'execute')::text))::text,
  'true,true',
  'both app roles can still call check_rate_limit'
);

insert into _tap (line)
select is(
  ((select count(*) from pg_proc p, aclexplode(p.proacl) a where p.oid = 'public.check_rate_limit(text,text,integer,integer)'::regprocedure and a.grantee = 0))::text,
  '0',
  '...and PUBLIC cannot'
);

insert into _tap (line)
select is(
  ((select (p.prosecdef and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%'))::text from pg_proc p where p.oid = 'public.check_rate_limit(text,text,integer,integer)'::regprocedure))::text,
  'true',
  'the function is still SECURITY DEFINER with a pinned search_path'
);

insert into _tap (line)
select is(
  ((select f.v from public._fixture f where f.k = 'c_rows_before'))::text,
  '2',
  'setup: a recent and an old song_search row exist for one digest'
);

insert into _tap (line)
select is(
  ((select f.v from public._fixture f where f.k = 'cleanup_ran'))::text,
  'true',
  'the clean-up ran and removed rows'
);

insert into _tap (line)
select is(
  ((select f.v from public._fixture f where f.k = 'c_rows_after'))::text,
  '1',
  '...it removed the old song_search row and kept the recent one'
);

insert into _tap (line)
select is(
  ((select f.v from public._fixture f where f.k = 'd_rows_after'))::text,
  '0',
  '...and the 40-day-old row that the constraint test inserted'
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
