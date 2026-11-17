-- pgTAP: 0034, deleting a campaign link nobody has joined through.
--
-- Run it AFTER 0034 is applied, as `begin;` plus this file, in the SQL editor
-- with "Run without RLS". It ends by raising on purpose, which prints the report
-- and rolls everything back (docs/WORKFLOW.md).
--
-- What it proves
--   * a member who is not a manager is refused (manager_only, P0026) and the link
--     is still there; signed out is refused outright.
--   * a MEMBER link and an ARTIST link are refused (link_not_deletable, P0068) and
--     are still there.
--   * a campaign link somebody joined through is refused (link_has_joins, P0067),
--     is still there, and the joiner's attribution is untouched.
--   * an unknown id is link_not_found (P0028) and a null id is invalid_link
--     (P0029).
--   * an unused campaign link IS deleted, by a manager and by an admin (is_manager()
--     is true for an admin).
--   * a deleted slug reads 'invalid' on the join page, and can be used again.
--   * the function is granted to authenticated and never to anon.
--
-- Not covered
--   * The race the header of 0034 describes (a join in flight holds a KEY SHARE
--     lock that the function's FOR UPDATE waits for). One transaction cannot run
--     two sessions; 02_redeem_invite_race_test.sql shows the shape if you want one.
--   * The delete button, its second-tap confirmation and the messages. App side.
--
-- Plan: 17.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(17);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   P   an ordinary member (a trigger gave them a member link)
--   M   a manager
--   A   an admin
--   AR  an artist (a trigger gave them an artist link)
--   W   a member who joined through campaign C1
--   C1  a campaign link with a joiner
--   C2  unused, deleted by the manager
--   C3  unused, deleted by the admin
--   C4  unused, a non-manager tries to delete it
-- ---------------------------------------------------------------------------
delete from public.referral_links where slug in ('t21-with-joiner', 't21-unused-m', 't21-unused-a', 't21-unused-p');
delete from auth.users where id in ('21a00001-0000-0000-0000-000000000001', '21a00002-0000-0000-0000-000000000002', '21a00003-0000-0000-0000-000000000003', '21a00004-0000-0000-0000-000000000004', '21a00005-0000-0000-0000-000000000005');

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '21a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't21.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '21a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't21.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '21a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't21.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '21a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't21.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '21a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't21.5@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, is_admin)
values
  ('21a00001-0000-0000-0000-000000000001', 'T21 Member', true, array[]::text[], '{}'::text[], false, false),
  ('21a00002-0000-0000-0000-000000000002', 'T21 Manager', true, array[]::text[], '{}'::text[], true, false),
  ('21a00003-0000-0000-0000-000000000003', 'T21 Admin', true, array[]::text[], '{}'::text[], false, true);

insert into public.profiles
  (id, display_name, display_name_set, genres, intents)
values ('21a00004-0000-0000-0000-000000000004', 'T21 Artist', true, array[]::text[], '{}'::text[]);

insert into public.artists (id, artist_name) values ('21a00004-0000-0000-0000-000000000004', 'T21 Act');

insert into public.referral_links (id, slug, kind, label, owner_id, max_joins, active)
values
  ('21c00001-0000-0000-0000-000000000001', 't21-with-joiner', 'campaign', 'T21 With Joiner', null, 10, true),
  ('21c00002-0000-0000-0000-000000000002', 't21-unused-m', 'campaign', 'T21 Unused M', null, 10, true),
  ('21c00003-0000-0000-0000-000000000003', 't21-unused-a', 'campaign', 'T21 Unused A', null, 10, true),
  ('21c00004-0000-0000-0000-000000000004', 't21-unused-p', 'campaign', 'T21 Unused P', null, 10, true);

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, referred_by_link)
values ('21a00005-0000-0000-0000-000000000005', 'T21 Joiner', true, array[]::text[], '{}'::text[], '21c00001-0000-0000-0000-000000000001');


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

reset role;
insert into public._fixture (k, v)
select 'p_member_link', coalesce((select l.id from public.referral_links l where l.owner_id = '21a00001-0000-0000-0000-000000000001' and l.kind = 'member')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'ar_artist_link', coalesce((select l.id from public.referral_links l where l.owner_id = '21a00004-0000-0000-0000-000000000004' and l.kind = 'artist')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"21a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('del_nonmanager', $sql$
  select public.delete_campaign_link('21c00004-0000-0000-0000-000000000004')
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('del_anon', $sql$
  select public.delete_campaign_link('21c00004-0000-0000-0000-000000000004')
$sql$);
set local request.jwt.claims =
  '{"sub":"21a00002-0000-0000-0000-000000000002","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('del_member_link', $sql$
  select public.delete_campaign_link((select v::uuid from public._fixture where k = 'p_member_link'))
$sql$);
select public._probe('del_artist_link', $sql$
  select public.delete_campaign_link((select v::uuid from public._fixture where k = 'ar_artist_link'))
$sql$);
select public._probe('del_with_joiner', $sql$
  select public.delete_campaign_link('21c00001-0000-0000-0000-000000000001')
$sql$);
select public._probe('del_unknown', $sql$
  select public.delete_campaign_link('21e00000-0000-0000-0000-00000000ffff')
$sql$);
select public._probe('del_null', $sql$
  select public.delete_campaign_link(null)
$sql$);
select public._probe('del_unused_manager', $sql$
  select public.delete_campaign_link('21c00002-0000-0000-0000-000000000002')
$sql$);
set local request.jwt.claims =
  '{"sub":"21a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('del_unused_admin', $sql$
  select public.delete_campaign_link('21c00003-0000-0000-0000-000000000003')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'c4_still', coalesce((select count(*) from public.referral_links where id = '21c00004-0000-0000-0000-000000000004')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'person_links_still', coalesce((select count(*) from public.referral_links l where l.id::text in (select v from public._fixture where k in ('p_member_link', 'ar_artist_link')))::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'c1_and_joiner', coalesce((select (select count(*) from public.referral_links where id = '21c00001-0000-0000-0000-000000000001') || '|' || (select (referred_by_link = '21c00001-0000-0000-0000-000000000001')::text from public.profiles where id = '21a00005-0000-0000-0000-000000000005'))::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'c2_gone', coalesce((select count(*) from public.referral_links where id = '21c00002-0000-0000-0000-000000000002')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'c3_gone', coalesce((select count(*) from public.referral_links where id = '21c00003-0000-0000-0000-000000000003')::text, '<null>');
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe_value('deleted_slug_status', $sql$
  select public.referral_link_status('t21-unused-m') ->> 'status'
$sql$);
reset role;
select public._probe('slug_reuse', $sql$
  insert into public.referral_links (slug, kind, label, owner_id, max_joins, active) values ('t21-unused-m', 'campaign', 'T21 Again', null, 10, true)
$sql$);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_nonmanager'),
  'P0026',
  'a member who is not a manager is refused: manager_only'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_anon'),
  '42501',
  'signed out: no execute privilege'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'c4_still'),
  '1',
  'and the link they tried to delete is still there'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_member_link'),
  'P0068',
  'a member link is refused: link_not_deletable'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_artist_link'),
  'P0068',
  'an artist link is refused: link_not_deletable'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'person_links_still'),
  '2',
  'both person links are still there'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_with_joiner'),
  'P0067',
  'a campaign link somebody joined through is refused: link_has_joins'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'c1_and_joiner'),
  '1|true',
  'it is still there and the joiner is still attributed to it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_unknown'),
  'P0028',
  'an unknown id: link_not_found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_null'),
  'P0029',
  'a null id: invalid_link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_unused_manager'),
  'ok',
  'a manager can delete an unused campaign link'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'c2_gone'),
  '0',
  'and it is gone'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'del_unused_admin'),
  'ok',
  'an admin can too'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'c3_gone'),
  '0',
  'and it is gone'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'deleted_slug_status'),
  'invalid',
  'a deleted slug reads invalid on the join page, not closed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'slug_reuse'),
  'ok',
  'and the slug can be used again'
);

insert into _tap (line)
select is(
  ((select concat_ws(',', has_function_privilege('anon', 'public.delete_campaign_link(uuid)', 'execute')::text, has_function_privilege('authenticated', 'public.delete_campaign_link(uuid)', 'execute')::text)))::text,
  'false,true',
  'granted to authenticated, never to anon'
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
