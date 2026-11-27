-- pgTAP: 0038, the report rate-limit bucket and beta_numbers().
--
-- Run it AFTER 0038 is applied (and 0036, 0037 before it), as `begin;` plus this file, in
-- the SQL editor with "Run without RLS". It ends by raising on purpose, which prints the
-- report and rolls everything back (docs/WORKFLOW.md).
--
-- What it proves
--   THE BUCKET
--   * check_rate_limit('report', ...) counts per digest, allows 10 and refuses the 11th by
--     returning false, and is counted apart from the same digest in another bucket.
--   * it was added to the guard AND the table CHECK together: the guard still refuses an
--     unknown bucket (22023), the CHECK accepts report and refuses reports (23514), lists
--     all nine names, is the only check that mentions the bucket and kept its name; the
--     older buckets still work; anon can still call the function.
--   BETA NUMBERS
--   * a member who is not a manager, a visitor with no profile and a signed-out caller are
--     refused (manager_only P0026, and no execute privilege for anon); a manager and an
--     admin are allowed.
--   * null dates, a backwards range and a range of 731 days are refused (invalid_range,
--     P0076); a range of exactly 730 days is allowed.
--   * against fixtures dated March 2020 (a month the application did not exist in, so no
--     real row can land in it), every one of the 27 columns has its exact expected value
--     for a week, for a single day (both ends included) and for a range with nothing in it
--     (zeros and nulls, no error).
--   * admins and managers are left out of EVERY count: both are given activity of every
--     kind in the range (joining, feed and band plays, events, decisions, handle taps,
--     reports, an application, a track) and none of it appears in any total; a pair that
--     includes an admin is not a mutual match; a member's hi about an admin still counts
--     as the member's hi; a report whose reporter deleted their account (null) is kept.
--   * nothing in the result can carry an id: exactly 27 output columns, every one bigint
--     or numeric, so no uuid, text, json or array; it is SECURITY DEFINER with a pinned
--     search_path and granted to authenticated and never to anon.
--
-- Not covered
--   * The 50-email limit and the page: app side.
--   * That the range arithmetic is right at a Lagos day boundary other than the ones the
--     fixtures use (timestamps are placed a few hours inside each day).
--
-- Plan: 29.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(29);

-- ---------------------------------------------------------------------------
-- Fixtures: a week in March 2020 (Lagos is UTC+1). Every timestamp sits a few hours
-- inside its Lagos day.
--
--   M1  joined Mar 1, onboarded     M2  joined Mar 1, onboarded
--   M3  joined Mar 2, NOT onboarded M4  joined Mar 3, onboarded
--   M5  joined Feb 20 (an artist)   M6  joined Mar 9 (after the range)
--   ADM an admin    MGR a manager   (both joined in the range, active in every way)
--   N   signed in with no profile
-- ---------------------------------------------------------------------------
delete from auth.users where id in ('25a00001-0000-0000-0000-000000000001', '25a00002-0000-0000-0000-000000000002', '25a00003-0000-0000-0000-000000000003', '25a00004-0000-0000-0000-000000000004', '25a00005-0000-0000-0000-000000000005', '25a00006-0000-0000-0000-000000000006', '25a00007-0000-0000-0000-000000000007', '25a00008-0000-0000-0000-000000000008', '25a00009-0000-0000-0000-000000000009');

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '25a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't25.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '25a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't25.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '25a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't25.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '25a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't25.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '25a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't25.5@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '25a00006-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 't25.6@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '25a00007-0000-0000-0000-000000000007', 'authenticated', 'authenticated', 't25.7@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '25a00008-0000-0000-0000-000000000008', 'authenticated', 'authenticated', 't25.8@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '25a00009-0000-0000-0000-000000000009', 'authenticated', 'authenticated', 't25.9@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, is_admin, created_at, oau_verified_at)
values
  ('25a00001-0000-0000-0000-000000000001', 'T25 One', true, array[]::text[], array['friends']::text[], false, false, '2020-03-01 09:00+00', '2020-03-04 12:00+00'),
  ('25a00002-0000-0000-0000-000000000002', 'T25 Two', true, array[]::text[], array['friends']::text[], false, false, '2020-03-01 12:00+00', '2020-03-09 12:00+00'),
  ('25a00003-0000-0000-0000-000000000003', 'T25 Three', true, array[]::text[], '{}'::text[], false, false, '2020-03-02 12:00+00', null),
  ('25a00004-0000-0000-0000-000000000004', 'T25 Four', true, array[]::text[], array['friends']::text[], false, false, '2020-03-03 12:00+00', '2020-03-06 12:00+00'),
  ('25a00005-0000-0000-0000-000000000005', 'T25 Five', true, array[]::text[], array['friends']::text[], false, false, '2020-02-20 12:00+00', null),
  ('25a00006-0000-0000-0000-000000000006', 'T25 Six', true, array[]::text[], array['friends']::text[], false, false, '2020-03-09 12:00+00', null),
  ('25a00007-0000-0000-0000-000000000007', 'T25 Admin', true, array[]::text[], array['friends']::text[], false, true, '2020-03-02 12:00+00', '2020-03-04 12:00+00'),
  ('25a00008-0000-0000-0000-000000000008', 'T25 Manager', true, array[]::text[], array['friends']::text[], true, false, '2020-03-03 12:00+00', null);

insert into public.artists (id, artist_name)
values ('25a00005-0000-0000-0000-000000000005', 'T25 Act Five'), ('25a00007-0000-0000-0000-000000000007', 'T25 Act Admin');

insert into public.tracks
  (id, artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status, created_at)
values
  ('25c00001-0000-0000-0000-000000000001', '25a00005-0000-0000-0000-000000000005', 'T25 One', 'Gospel', '25a00005-0000-0000-0000-000000000005/' || gen_random_uuid()::text || '.mp3', 1024, now(), 'published', '2020-03-02 12:00+00'),
  ('25c00002-0000-0000-0000-000000000002', '25a00005-0000-0000-0000-000000000005', 'T25 Two', 'Gospel', '25a00005-0000-0000-0000-000000000005/' || gen_random_uuid()::text || '.mp3', 1024, now(), 'published', '2020-03-03 12:00+00'),
  ('25c00003-0000-0000-0000-000000000003', '25a00005-0000-0000-0000-000000000005', 'T25 Three (before the range)', 'Gospel', '25a00005-0000-0000-0000-000000000005/' || gen_random_uuid()::text || '.mp3', 1024, now(), 'published', '2020-02-25 12:00+00'),
  ('25c00004-0000-0000-0000-000000000004', '25a00007-0000-0000-0000-000000000007', 'T25 Admin Track', 'Gospel', '25a00007-0000-0000-0000-000000000007/' || gen_random_uuid()::text || '.mp3', 1024, now(), 'published', '2020-03-04 12:00+00');

-- Feed plays. M1 within 24h of joining (activated), M2 26h after (not), M3 within 24h but
-- not onboarded (not), M4 within 24h (activated), M5 twice, M6 after the range, M5 before it;
-- ADM and MGR within 24h of joining (never counted).
insert into public.track_plays (user_id, track_id, played_at, source)
values
  ('25a00001-0000-0000-0000-000000000001', '25c00001-0000-0000-0000-000000000001', '2020-03-01 11:00+00', 'feed'),
  ('25a00002-0000-0000-0000-000000000002', '25c00001-0000-0000-0000-000000000001', '2020-03-02 14:00+00', 'feed'),
  ('25a00003-0000-0000-0000-000000000003', '25c00001-0000-0000-0000-000000000001', '2020-03-02 13:00+00', 'feed'),
  ('25a00004-0000-0000-0000-000000000004', '25c00001-0000-0000-0000-000000000001', '2020-03-03 13:00+00', 'feed'),
  ('25a00005-0000-0000-0000-000000000005', '25c00002-0000-0000-0000-000000000002', '2020-03-04 10:00+00', 'feed'),
  ('25a00005-0000-0000-0000-000000000005', '25c00002-0000-0000-0000-000000000002', '2020-03-05 10:00+00', 'feed'),
  ('25a00005-0000-0000-0000-000000000005', '25c00002-0000-0000-0000-000000000002', '2020-02-25 10:00+00', 'feed'),
  ('25a00006-0000-0000-0000-000000000006', '25c00001-0000-0000-0000-000000000001', '2020-03-10 10:00+00', 'feed'),
  ('25a00007-0000-0000-0000-000000000007', '25c00001-0000-0000-0000-000000000001', '2020-03-02 13:00+00', 'feed'),
  ('25a00008-0000-0000-0000-000000000008', '25c00001-0000-0000-0000-000000000001', '2020-03-03 13:00+00', 'feed');

-- Band plays: M1 twice, M5 once, ADM once (never counted).
insert into public.track_plays (user_id, track_id, played_at, source)
values
  ('25a00001-0000-0000-0000-000000000001', '25c00001-0000-0000-0000-000000000001', '2020-03-02 10:00+00', 'ambient'),
  ('25a00001-0000-0000-0000-000000000001', '25c00002-0000-0000-0000-000000000002', '2020-03-02 11:00+00', 'ambient'),
  ('25a00005-0000-0000-0000-000000000005', '25c00002-0000-0000-0000-000000000002', '2020-03-03 10:00+00', 'ambient'),
  ('25a00007-0000-0000-0000-000000000007', '25c00001-0000-0000-0000-000000000001', '2020-03-02 10:00+00', 'ambient');

insert into public.ambient_taps (user_id, track_id, tap_day)
values ('25a00001-0000-0000-0000-000000000001', '25c00001-0000-0000-0000-000000000001', '2020-03-02'), ('25a00007-0000-0000-0000-000000000007', '25c00001-0000-0000-0000-000000000001', '2020-03-02');

-- Events. active_day: M1 on Mar 2 (day 1) and Mar 8 (day 7, AFTER the range), M4 on Mar 4 (day 1),
-- M5 on Mar 3; ADM and MGR as well (never counted).
insert into public.app_events (user_id, name, detail, event_day)
values
  ('25a00001-0000-0000-0000-000000000001', 'active_day', null, '2020-03-02'),
  ('25a00001-0000-0000-0000-000000000001', 'active_day', null, '2020-03-08'),
  ('25a00004-0000-0000-0000-000000000004', 'active_day', null, '2020-03-04'),
  ('25a00005-0000-0000-0000-000000000005', 'active_day', null, '2020-03-03'),
  ('25a00007-0000-0000-0000-000000000007', 'active_day', null, '2020-03-02'),
  ('25a00008-0000-0000-0000-000000000008', 'active_day', null, '2020-03-04'),
  ('25a00001-0000-0000-0000-000000000001', 'matches_opened', null, '2020-03-02'),
  ('25a00005-0000-0000-0000-000000000005', 'matches_opened', null, '2020-03-03'),
  ('25a00007-0000-0000-0000-000000000007', 'matches_opened', null, '2020-03-02'),
  ('25a00001-0000-0000-0000-000000000001', 'handle_tapped', 'whatsapp', '2020-03-04'),
  ('25a00005-0000-0000-0000-000000000005', 'handle_tapped', 'whatsapp', '2020-03-04'),
  ('25a00002-0000-0000-0000-000000000002', 'handle_tapped', 'instagram', '2020-03-05'),
  ('25a00007-0000-0000-0000-000000000007', 'handle_tapped', 'whatsapp', '2020-03-04'),
  ('25a00008-0000-0000-0000-000000000008', 'handle_tapped', 'instagram', '2020-03-04');

-- Decisions. M1 and M2 said hi to each other (mutual, completed Mar 4). M1 passed M3. M4 said hi to M1
-- (one-way). M1 said hi to ADM and ADM to M1 (a pair with an admin: M1's hi counts, the pair is no
-- mutual match, ADM's hi is not counted). ADM passed M2, MGR said hi to M1 (never counted).
-- M5 and M6 said hi to each other AFTER the range.
insert into public.match_decisions (viewer_id, candidate_id, decision, created_at)
values
  ('25a00001-0000-0000-0000-000000000001', '25a00002-0000-0000-0000-000000000002', 'hi', '2020-03-03 10:00+00'),
  ('25a00002-0000-0000-0000-000000000002', '25a00001-0000-0000-0000-000000000001', 'hi', '2020-03-04 10:00+00'),
  ('25a00001-0000-0000-0000-000000000001', '25a00003-0000-0000-0000-000000000003', 'pass', '2020-03-03 11:00+00'),
  ('25a00004-0000-0000-0000-000000000004', '25a00001-0000-0000-0000-000000000001', 'hi', '2020-03-05 10:00+00'),
  ('25a00001-0000-0000-0000-000000000001', '25a00007-0000-0000-0000-000000000007', 'hi', '2020-03-03 12:00+00'),
  ('25a00007-0000-0000-0000-000000000007', '25a00001-0000-0000-0000-000000000001', 'hi', '2020-03-04 12:00+00'),
  ('25a00007-0000-0000-0000-000000000007', '25a00002-0000-0000-0000-000000000002', 'pass', '2020-03-04 12:00+00'),
  ('25a00008-0000-0000-0000-000000000008', '25a00001-0000-0000-0000-000000000001', 'hi', '2020-03-04 12:00+00'),
  ('25a00005-0000-0000-0000-000000000005', '25a00006-0000-0000-0000-000000000006', 'hi', '2020-03-10 10:00+00'),
  ('25a00006-0000-0000-0000-000000000006', '25a00005-0000-0000-0000-000000000005', 'hi', '2020-03-10 11:00+00');

-- Artist applications: M2 (approved Mar 4), M3 (declined Mar 6), ADM (pending), M6 (after the range).
insert into public.artist_applications (user_id, artist_name, status, created_at, decided_at)
values
  ('25a00002-0000-0000-0000-000000000002', 'T25 Applicant Two', 'approved', '2020-03-03 10:00+00', '2020-03-04 10:00+00'),
  ('25a00003-0000-0000-0000-000000000003', 'T25 Applicant Three', 'declined', '2020-03-05 10:00+00', '2020-03-06 10:00+00'),
  ('25a00007-0000-0000-0000-000000000007', 'T25 Applicant Admin', 'pending', '2020-03-03 10:00+00', null),
  ('25a00006-0000-0000-0000-000000000006', 'T25 Applicant Six', 'pending', '2020-03-10 10:00+00', null);

-- Reports. R1: M1 reports M2, actioned after 6 h. R2: M2 reports M3, still open. R3: a reporter who
-- deleted their account (null) about M4, dismissed after 10 h. R4 and R5: filed by ADM and MGR (never counted).
insert into public.reports (reporter_id, item_type, subject_id, reason, status, created_at, closed_at)
values
  ('25a00001-0000-0000-0000-000000000001', 'person', '25a00002-0000-0000-0000-000000000002', 'harassment', 'actioned', '2020-03-02 10:00+00', '2020-03-02 16:00+00'),
  ('25a00002-0000-0000-0000-000000000002', 'person', '25a00003-0000-0000-0000-000000000003', 'spam_scam', 'open', '2020-03-03 10:00+00', null),
  (null, 'person', '25a00004-0000-0000-0000-000000000004', 'impersonation', 'dismissed', '2020-03-04 10:00+00', '2020-03-04 20:00+00'),
  ('25a00007-0000-0000-0000-000000000007', 'person', '25a00001-0000-0000-0000-000000000001', 'harassment', 'open', '2020-03-03 10:00+00', null),
  ('25a00008-0000-0000-0000-000000000008', 'person', '25a00002-0000-0000-0000-000000000002', 'spam_scam', 'actioned', '2020-03-03 10:00+00', '2020-03-03 12:00+00');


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
  '{"sub":"25a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('rb1', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb2', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb3', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb4', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb5', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb6', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb7', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb8', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb9', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb10', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb11', $sql$
  select public.check_rate_limit('report', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb_other_bucket', $sql$
  select public.check_rate_limit('oau_code', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)::text
$sql$);
select public._probe_value('rb_old_ip', $sql$
  select public.check_rate_limit('ip', '8888888888888888888888888888888888888888888888888888888888888888', 10, 3600)::text
$sql$);
select public._probe_value('rb_old_song', $sql$
  select public.check_rate_limit('song_search', '8888888888888888888888888888888888888888888888888888888888888888', 10, 3600)::text
$sql$);
select public._probe('rb_bogus', $sql$
  select public.check_rate_limit('reports', '9999999999999999999999999999999999999999999999999999999999999999', 10, 3600)
$sql$);
reset role;
select public._probe('rb_table_ok', $sql$
  insert into public.signup_attempts (bucket, key_hash, window_start, attempts) values ('report', '7777777777777777777777777777777777777777777777777777777777777777', now() - interval '40 days', 1)
$sql$);
select public._probe('rb_table_bad', $sql$
  insert into public.signup_attempts (bucket, key_hash, window_start, attempts) values ('reports', '7777777777777777777777777777777777777777777777777777777777777777', now() - interval '40 days', 1)
$sql$);
set local request.jwt.claims =
  '{"sub":"25a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('bn_member', $sql$
  select count(*) from public.beta_numbers('2020-03-01', '2020-03-07')
$sql$);
set local request.jwt.claims =
  '{"sub":"25a00009-0000-0000-0000-000000000009","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('bn_no_profile', $sql$
  select count(*) from public.beta_numbers('2020-03-01', '2020-03-07')
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('bn_anon', $sql$
  select count(*) from public.beta_numbers('2020-03-01', '2020-03-07')
$sql$);
set local request.jwt.claims =
  '{"sub":"25a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('bn_manager', $sql$
  select count(*) from public.beta_numbers('2020-03-01', '2020-03-07')
$sql$);
set local request.jwt.claims =
  '{"sub":"25a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('bn_admin', $sql$
  select count(*) from public.beta_numbers('2020-03-01', '2020-03-07')
$sql$);
select public._probe('bn_null_from', $sql$
  select * from public.beta_numbers(null, '2020-03-07')
$sql$);
select public._probe('bn_null_to', $sql$
  select * from public.beta_numbers('2020-03-01', null)
$sql$);
select public._probe('bn_backwards', $sql$
  select * from public.beta_numbers('2020-03-07', '2020-03-01')
$sql$);
select public._probe('bn_731_days', $sql$
  select * from public.beta_numbers('2020-01-01', '2022-01-01')
$sql$);
select public._probe('bn_730_days', $sql$
  select * from public.beta_numbers('2020-01-01', '2021-12-31')
$sql$);
select public._probe_value('bn_week', $sql$
  select concat_ws('|', coalesce(b.joins::text, '-'), coalesce(b.activated::text, '-'), coalesce(b.day1_eligible::text, '-'), coalesce(b.day1_return::text, '-'), coalesce(b.day7_eligible::text, '-'), coalesce(b.day7_return::text, '-'), coalesce(b.members_active_in_range::text, '-'), coalesce(b.matches_opened::text, '-'), coalesce(b.says_hi::text, '-'), coalesce(b.passes::text, '-'), coalesce(b.mutual_matches::text, '-'), coalesce(b.handle_taps_whatsapp::text, '-'), coalesce(b.handle_taps_instagram::text, '-'), coalesce(b.mutuals_with_a_handle_tap::text, '-'), coalesce(b.feed_plays::text, '-'), coalesce(b.ambient_plays::text, '-'), coalesce(b.ambient_taps::text, '-'), coalesce(b.ambient_tap_rate::text, '-'), coalesce(b.members_total::text, '-'), coalesce(b.oau_verified::text, '-'), coalesce(b.oau_verified_pct::text, '-'), coalesce(b.artist_applications::text, '-'), coalesce(b.artists_approved::text, '-'), coalesce(b.tracks_published::text, '-'), coalesce(b.reports_filed::text, '-'), coalesce(b.reports_closed::text, '-'), coalesce(b.median_hours_to_first_action::text, '-')) from public.beta_numbers('2020-03-01', '2020-03-07') b
$sql$);
select public._probe_value('bn_one_day', $sql$
  select concat_ws('|', coalesce(b.joins::text, '-'), coalesce(b.activated::text, '-'), coalesce(b.day1_eligible::text, '-'), coalesce(b.day1_return::text, '-'), coalesce(b.day7_eligible::text, '-'), coalesce(b.day7_return::text, '-'), coalesce(b.members_active_in_range::text, '-'), coalesce(b.matches_opened::text, '-'), coalesce(b.says_hi::text, '-'), coalesce(b.passes::text, '-'), coalesce(b.mutual_matches::text, '-'), coalesce(b.handle_taps_whatsapp::text, '-'), coalesce(b.handle_taps_instagram::text, '-'), coalesce(b.mutuals_with_a_handle_tap::text, '-'), coalesce(b.feed_plays::text, '-'), coalesce(b.ambient_plays::text, '-'), coalesce(b.ambient_taps::text, '-'), coalesce(b.ambient_tap_rate::text, '-'), coalesce(b.members_total::text, '-'), coalesce(b.oau_verified::text, '-'), coalesce(b.oau_verified_pct::text, '-'), coalesce(b.artist_applications::text, '-'), coalesce(b.artists_approved::text, '-'), coalesce(b.tracks_published::text, '-'), coalesce(b.reports_filed::text, '-'), coalesce(b.reports_closed::text, '-'), coalesce(b.median_hours_to_first_action::text, '-')) from public.beta_numbers('2020-03-01', '2020-03-01') b
$sql$);
select public._probe_value('bn_empty', $sql$
  select concat_ws('|', coalesce(b.joins::text, '-'), coalesce(b.activated::text, '-'), coalesce(b.day1_eligible::text, '-'), coalesce(b.day1_return::text, '-'), coalesce(b.day7_eligible::text, '-'), coalesce(b.day7_return::text, '-'), coalesce(b.members_active_in_range::text, '-'), coalesce(b.matches_opened::text, '-'), coalesce(b.says_hi::text, '-'), coalesce(b.passes::text, '-'), coalesce(b.mutual_matches::text, '-'), coalesce(b.handle_taps_whatsapp::text, '-'), coalesce(b.handle_taps_instagram::text, '-'), coalesce(b.mutuals_with_a_handle_tap::text, '-'), coalesce(b.feed_plays::text, '-'), coalesce(b.ambient_plays::text, '-'), coalesce(b.ambient_taps::text, '-'), coalesce(b.ambient_tap_rate::text, '-'), coalesce(b.members_total::text, '-'), coalesce(b.oau_verified::text, '-'), coalesce(b.oau_verified_pct::text, '-'), coalesce(b.artist_applications::text, '-'), coalesce(b.artists_approved::text, '-'), coalesce(b.tracks_published::text, '-'), coalesce(b.reports_filed::text, '-'), coalesce(b.reports_closed::text, '-'), coalesce(b.median_hours_to_first_action::text, '-')) from public.beta_numbers('2019-01-01', '2019-01-07') b
$sql$);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rb1'),
  'true',
  'the report bucket counts: the first report in the hour is allowed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rb10'),
  'true',
  'the tenth is allowed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rb11'),
  'false',
  'the eleventh is over the limit'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rb_other_bucket'),
  'true',
  'the same digest in another bucket is counted separately'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rb_old_ip'),
  'true',
  'the ip bucket still works'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rb_old_song'),
  'true',
  'and song_search'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rb_bogus'),
  '22023',
  'the guard is still closed: reports (plural) is not a bucket'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rb_table_ok'),
  'ok',
  'the table CHECK accepts report'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rb_table_bad'),
  '23514',
  'and still refuses a bucket that is not on the list'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', (select count(*) from unnest(array['ip','email','join_ip','join_email','join_miss','song_search','oau_code','oau_email','report']) n where (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.signup_attempts'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%bucket%') like '%''' || n || '''%'), (select count(*) from pg_constraint where conrelid = 'public.signup_attempts'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%bucket%'), (select conname from pg_constraint where conrelid = 'public.signup_attempts'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%bucket%'))))::text,
  '9|1|signup_attempts_bucket_known',
  'the CHECK lists all nine buckets, is the only one that mentions the bucket, and kept its name'
);

insert into _tap (line)
select is(
  ((select has_function_privilege('anon', 'public.check_rate_limit(text, text, integer, integer)', 'execute')))::text,
  'true',
  'anon can still call check_rate_limit (the join page runs signed out)'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_member'),
  'P0026',
  'a member who is not a manager is refused: manager_only'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_no_profile'),
  'P0026',
  'signed in with no profile: manager_only'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_anon'),
  '42501',
  'signed out: no execute privilege'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_manager'),
  '1',
  'a manager gets exactly one row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_admin'),
  '1',
  'and so does an admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_null_from'),
  'P0076',
  'a null start date is refused: invalid_range'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_null_to'),
  'P0076',
  'a null end date is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_backwards'),
  'P0076',
  'a backwards range is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_731_days'),
  'P0076',
  'a range of 731 days is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_730_days'),
  'ok',
  'a range of exactly 730 days is allowed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_week'),
  '4|2|4|2|4|1|3|2|4|1|1|2|1|1|6|3|1|0.3333|5|2|40.0|2|1|2|3|2|8.0',
  'every one of the 27 columns has its expected value for the week (admins and managers left out of all of them)'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_one_day'),
  '2|1|2|1|2|1|0|0|0|0|0|0|0|0|1|0|0|-|3|0|0.0|0|0|0|0|0|-',
  'a single day is one range, both ends included, and its 27 values are right'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bn_empty'),
  '0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|-|0|0|-|0|0|0|0|0|-',
  'a range with nothing in it is zeros and nulls, not an error'
);

insert into _tap (line)
select is(
  ((select pg_get_function_result('public.beta_numbers(date, date)'::regprocedure)))::text,
  'TABLE(joins bigint, activated bigint, day1_eligible bigint, day1_return bigint, day7_eligible bigint, day7_return bigint, members_active_in_range bigint, matches_opened bigint, says_hi bigint, passes bigint, mutual_matches bigint, handle_taps_whatsapp bigint, handle_taps_instagram bigint, mutuals_with_a_handle_tap bigint, feed_plays bigint, ambient_plays bigint, ambient_taps bigint, ambient_tap_rate numeric, members_total bigint, oau_verified bigint, oau_verified_pct numeric, artist_applications bigint, artists_approved bigint, tracks_published bigint, reports_filed bigint, reports_closed bigint, median_hours_to_first_action numeric)',
  'the 27 output columns are exactly the ones promised'
);

insert into _tap (line)
select is(
  ((select count(*) from pg_proc p, unnest(p.proallargtypes, p.proargmodes) as u(typ, mode) where p.oid = 'public.beta_numbers(date, date)'::regprocedure and u.mode = 't' and u.typ not in ('bigint'::regtype::oid, 'numeric'::regtype::oid)))::text,
  '0',
  'every output column is a bigint or a numeric: none could carry an id, a name, a handle or an array'
);

insert into _tap (line)
select is(
  ((select pg_get_function_result('public.beta_numbers(date, date)'::regprocedure) !~ '(uuid|text|json|bytea|\[\])'))::text,
  'true',
  'the result type mentions no uuid, text, json, bytea or array'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', prosecdef::text, array_to_string(proconfig, ',')) from pg_proc where oid = 'public.beta_numbers(date, date)'::regprocedure))::text,
  'true|search_path=""',
  'it is SECURITY DEFINER with a pinned, empty search_path'
);

insert into _tap (line)
select is(
  ((select concat_ws(',', has_function_privilege('anon', 'public.beta_numbers(date, date)', 'execute')::text, has_function_privilege('authenticated', 'public.beta_numbers(date, date)', 'execute')::text)))::text,
  'false,true',
  'granted to authenticated and never to anon'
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
