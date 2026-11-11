-- pgTAP: referral links — the manager and admin surface (0018).
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: fixtures, probe table, temp table, and the app_settings
-- and referral_links edits below. Nothing is kept. That RAISE is also how the
-- results reach you: the Supabase SQL Editor shows only the last statement's
-- result, so every assertion appends a line to a temp table and the exception
-- message carries the whole transcript.
--
-- The results appear as the text of a red error. Read it line by line; any
-- line starting "not ok" is a failure, and the line after it says which case.
--
-- MUST run inside a transaction, and here that is sharper than usual. This
-- file calls update_limits() and set_terms_version(), which WRITE
-- public.app_settings: it raises the member and artist link defaults, and it
-- changes the terms version, which in production sends every member back
-- through the consent interstitial. Run it without the leading `begin;` and
-- those changes COMMIT. It also uses SET LOCAL ROLE, which outside a
-- transaction is silently lost, so every assertion would pass for the wrong
-- reason.
--
-- The boundary this file exists to pin down: is_manager() returns true for an
-- admin as well as a manager, so almost everything here is manager-gated. Two
-- functions are not — update_limits() and set_terms_version() call is_admin()
-- instead, and a manager must be REFUSED by both. That distinction is easy to
-- erase by accident, and cases 40 and 48 are what would catch it.
--
-- What this file does NOT test:
--
--   * The /admin/links screen itself. These are the functions behind it.
--   * Whether list_links()'s 200-row limit truncates correctly. It is a display
--     cap, not a boundary, and standing up 201 links to prove it would cost
--     more than it tells anyone.

create extension if not exists pgtap with schema extensions;

-- Collects the TAP lines. The editor shows only the last statement, so each
-- assertion appends here and the final RAISE reads the whole table back.
create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(50);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   M   plain member, no flags
--   G   manager  (is_manager = true, is_admin = false)
--   D   admin    (is_admin  = true)
--   X   signed in, no profile
--   AR  member + artist "Studio Ten", ACTIVE artist link
--   AI  member + artist "Quiet Ten",  artist link switched OFF
--   J1  member who joined through AR's artist link AND played a track
--   J2  member who joined through M's member link and never played
--
-- J1 and J2 are the two sides of the "active" definition: a joiner counts as
-- active only with a track_plays row inside seven days of joining. Without
-- both, active_7d could be returning joins and nobody would notice.
--
-- is_manager and is_admin are set by a direct UPDATE as the owner. There is no
-- client grant on either column and there must never be one, so this is the
-- only way to stand up the roles.
-- ---------------------------------------------------------------------------

-- Cleanup names only fixture ids. referral_links goes FIRST: owner_id is
-- ON DELETE SET NULL, so once the profiles are gone the links cannot be found
-- by owner any more.
delete from public.referral_links
 where owner_id in (
   '10a11111-0000-0000-0000-000000000001',
   '10a22222-0000-0000-0000-000000000002',
   '10a33333-0000-0000-0000-000000000003',
   '10a55555-0000-0000-0000-000000000005',
   '10a66666-0000-0000-0000-000000000006',
   '10a77777-0000-0000-0000-000000000007',
   '10a88888-0000-0000-0000-000000000008'
 )
    or slug in ('ten-campaign', 'ten-explicit', 'ten-default', 'ten-dupe');

delete from public.track_plays where user_id in (
  '10a66666-0000-0000-0000-000000000006',
  '10a77777-0000-0000-0000-000000000007'
);

delete from public.tracks where artist_id in (
  '10a55555-0000-0000-0000-000000000005',
  '10a88888-0000-0000-0000-000000000008'
);

delete from public.artists where id in (
  '10a55555-0000-0000-0000-000000000005',
  '10a88888-0000-0000-0000-000000000008'
);

-- profiles cascade from auth.users (0001), so deleting the users is enough.
delete from auth.users where id in (
  '10a11111-0000-0000-0000-000000000001',
  '10a22222-0000-0000-0000-000000000002',
  '10a33333-0000-0000-0000-000000000003',
  '10a44444-0000-0000-0000-000000000004',
  '10a55555-0000-0000-0000-000000000005',
  '10a66666-0000-0000-0000-000000000006',
  '10a77777-0000-0000-0000-000000000007',
  '10a88888-0000-0000-0000-000000000008'
);

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   '10a11111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 'ten.member@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '10a22222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 'ten.manager@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '10a33333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'ten.admin@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '10a44444-0000-0000-0000-000000000004',
   'authenticated', 'authenticated', 'ten.outsider@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '10a55555-0000-0000-0000-000000000005',
   'authenticated', 'authenticated', 'ten.artist@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '10a66666-0000-0000-0000-000000000006',
   'authenticated', 'authenticated', 'ten.joiner1@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '10a77777-0000-0000-0000-000000000007',
   'authenticated', 'authenticated', 'ten.joiner2@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '10a88888-0000-0000-0000-000000000008',
   'authenticated', 'authenticated', 'ten.quiet@example.edu', '',
   now(), now(), now());

-- Each of these fires profiles_create_member_link (0016).
insert into public.profiles (id, display_name)
values
  ('10a11111-0000-0000-0000-000000000001', 'Ten Member'),
  ('10a22222-0000-0000-0000-000000000002', 'Ten Manager'),
  ('10a33333-0000-0000-0000-000000000003', 'Ten Admin'),
  ('10a55555-0000-0000-0000-000000000005', 'Ten Artist'),
  ('10a66666-0000-0000-0000-000000000006', 'Ten Joiner One'),
  ('10a77777-0000-0000-0000-000000000007', 'Ten Joiner Two'),
  ('10a88888-0000-0000-0000-000000000008', 'Ten Quiet');

update public.profiles
   set is_manager = true
 where id = '10a22222-0000-0000-0000-000000000002';

update public.profiles
   set is_admin = true
 where id = '10a33333-0000-0000-0000-000000000003';

-- Each of these fires artists_create_artist_link (0016).
insert into public.artists (id, artist_name)
values
  ('10a55555-0000-0000-0000-000000000005', 'Studio Ten'),
  ('10a88888-0000-0000-0000-000000000008', 'Quiet Ten');

-- AI's artist link is switched off, so artist_share_slug() must return null
-- for them: a Share button that cannot work should not render.
update public.referral_links
   set active = false
 where owner_id = '10a88888-0000-0000-0000-000000000008'
   and kind = 'artist';

-- J1 came through AR's artist link, J2 through M's member link.
update public.profiles
   set referred_by_link = (
         select l.id from public.referral_links l
          where l.owner_id = '10a55555-0000-0000-0000-000000000005'
            and l.kind = 'artist'
       )
 where id = '10a66666-0000-0000-0000-000000000006';

update public.profiles
   set referred_by_link = (
         select l.id from public.referral_links l
          where l.owner_id = '10a11111-0000-0000-0000-000000000001'
            and l.kind = 'member'
       )
 where id = '10a77777-0000-0000-0000-000000000007';

-- A published track for AR, inserted as the owner so the fixture does not
-- depend on publish_track() succeeding.
insert into public.tracks (
  artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status
)
values (
  '10a55555-0000-0000-0000-000000000005',
  'Ten Track',
  'Afrobeats',
  '10a55555-0000-0000-0000-000000000005/'
    || '00000000-0000-0000-0000-0000000000f1.mp3',
  1024,
  now(),
  'published'
);

-- J1 played it. track_plays has no client grants at all — record_play() is the
-- only way in — so this is inserted as the owner. played_at is now(), which is
-- inside seven days of J1's created_at, also now().
insert into public.track_plays (user_id, track_id, played_at)
select
  '10a66666-0000-0000-0000-000000000006',
  t.id,
  now()
from public.tracks t
where t.artist_id = '10a55555-0000-0000-0000-000000000005'
limit 1;

-- A campaign link sitting at EXACTLY the current campaign default. Section 8
-- raises that default and asserts this link did not move: a campaign link must
-- never be propagated to, and parking it on the old default is the only way to
-- prove the exclusion rather than a coincidence.
insert into public.referral_links (slug, kind, label, owner_id, max_joins, active)
select
  'ten-campaign',
  'campaign',
  'Ten Campaign',
  null,
  s.campaign_default_max_joins,
  true
from public.app_settings s
where s.id;

-- G's member link gets a hand-set cap, so section 8 can show that a cap
-- somebody chose survives a change to the kind default.
update public.referral_links
   set max_joins = 99
 where owner_id = '10a22222-0000-0000-0000-000000000002'
   and kind = 'member';

-- ---------------------------------------------------------------------------
-- Fixture lookups
--
-- Every value a probe needs that lives in a table no client role may read.
-- app_settings and referral_links carry no grants at all — test 09 asserts
-- that directly — so a probe running as a member or a manager cannot select
-- from either: it stops at 42501 before it ever reaches the function under
-- test. These values are resolved HERE, as the owner, and read back through a
-- table the probe roles are granted select on.
--
-- This is the "42501 before the constraint" trap in docs/SECURITY.md, lesson 3.
-- The first run of test 09 walked into it and reported 42501 for seventeen
-- cases; this file had the same fault in seven. A probe may only touch a locked
-- table while the role is reset to the owner.
-- ---------------------------------------------------------------------------
drop table if exists public._fixture;

create table public._fixture (k text primary key, v text not null);

grant select on public._fixture to anon, authenticated;

insert into public._fixture (k, v)
select 'campaign_default', s.campaign_default_max_joins::text
  from public.app_settings s
 where s.id;

insert into public._fixture (k, v)
select 'ten_campaign_id', l.id::text
  from public.referral_links l
 where l.slug = 'ten-campaign';

insert into public._fixture (k, v)
select 'm_member_link_id', l.id::text
  from public.referral_links l
 where l.owner_id = '10a11111-0000-0000-0000-000000000001'
   and l.kind = 'member';

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04_publishing_test.sql.
-- ---------------------------------------------------------------------------
drop table if exists public._role_probe;

create table public._role_probe (
  case_name text primary key,
  outcome text not null,
  -- The SQLSTATE's message, plus the identity the probe ran as:
  --   'caller=<uuid|anon> msg=<sqlerrm>'
  -- Never asserted on: `outcome` is what the tests compare, and it stays
  -- exactly 'ok', a count, a value, or the five-character SQLSTATE. Recorded so
  -- a case that ran as the wrong user is visible in the report instead of
  -- having to be inferred — claims are transaction-scoped, so a section that
  -- forgets to set them silently inherits the previous section's user. In this
  -- file that would be catastrophic: the whole point is which role may do what.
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
    values (
      p_case,
      'ok',
      'caller=' || coalesce((select auth.uid())::text, 'anon')
    )
    on conflict (case_name) do update
      set outcome = excluded.outcome,
          detail  = excluded.detail;
  exception
    -- ASSERT_FAILURE is not covered by OTHERS: OTHERS deliberately excludes it
    -- and QUERY_CANCELED. P0004 is ASSERT_FAILURE's SQLSTATE, and 0009 raises
    -- P0004 for a deliberate refusal, so without this branch such a refusal
    -- would escape the handler and abort the script instead of being recorded.
    -- Nothing in 0016-0018 uses P0004, but the harness must not depend on that.
    when assert_failure then
      insert into public._role_probe (case_name, outcome, detail)
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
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
    values (
      p_case,
      v_count::text,
      'caller=' || coalesce((select auth.uid())::text, 'anon')
    )
    on conflict (case_name) do update
      set outcome = excluded.outcome,
          detail  = excluded.detail;
  exception
    when assert_failure then
      insert into public._role_probe (case_name, outcome, detail)
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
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
    values (
      p_case,
      coalesce(v_value, '<null>'),
      'caller=' || coalesce((select auth.uid())::text, 'anon')
    )
    on conflict (case_name) do update
      set outcome = excluded.outcome,
          detail  = excluded.detail;
  exception
    when assert_failure then
      insert into public._role_probe (case_name, outcome, detail)
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
    when others then
      insert into public._role_probe (case_name, outcome, detail)
      values (
        p_case,
        sqlstate,
        'caller=' || coalesce((select auth.uid())::text, 'anon')
          || ' msg=' || coalesce(sqlerrm, '?')
      )
      on conflict (case_name) do update
        set outcome = excluded.outcome,
            detail  = excluded.detail;
  end;
end;
$$;

grant execute on function public._probe(text, text) to anon, authenticated;
grant execute on function public._probe_count(text, text) to anon, authenticated;
grant execute on function public._probe_value(text, text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1. Who is a manager, and who is an admin
--
-- is_manager() is true for BOTH, by design: an admin can do everything a
-- manager can. is_admin() is true for the admin only. Every later section
-- depends on that asymmetry.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"10a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value(
  'member_is_manager',
  $sql$ select public.is_manager()::text $sql$
);

set local request.jwt.claims =
  '{"sub":"10a22222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value(
  'manager_is_manager',
  $sql$ select public.is_manager()::text $sql$
);

select public._probe_value(
  'manager_is_admin',
  $sql$ select public.is_admin()::text $sql$
);

set local request.jwt.claims =
  '{"sub":"10a33333-0000-0000-0000-000000000003","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value(
  'admin_is_manager',
  $sql$ select public.is_manager()::text $sql$
);

select public._probe_value(
  'admin_is_admin',
  $sql$ select public.is_admin()::text $sql$
);

-- X is signed in but has no profile, so neither flag can be found. The
-- function reads false rather than raising.
set local request.jwt.claims =
  '{"sub":"10a44444-0000-0000-0000-000000000004","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value(
  'outsider_is_manager',
  $sql$ select public.is_manager()::text $sql$
);

-- ---------------------------------------------------------------------------
-- 2. get_limits()
--
-- The getter exists because app_settings has no grants at all: without it the
-- admin screen could not show the numbers it offers to change.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"10a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'limits_as_member',
  $sql$ select public.get_limits() $sql$
);

set local request.jwt.claims =
  '{"sub":"10a22222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

-- Asserted as "readable", not against a number. The probe runs as
-- authenticated, which cannot select app_settings to compare against, and
-- hard-coding the shipped default would make this case fail the first time
-- somebody legitimately changes it. That a manager gets a usable row is the
-- thing under test; the specific ceilings are section 8's business.
select public._probe_value(
  'limits_as_manager',
  $sql$
    select case
             when (public.get_limits()).max_members > 0
              and (public.get_limits()).terms_version <> ''
             then 'readable'
             else 'odd'
           end
  $sql$
);

-- ---------------------------------------------------------------------------
-- 3. The caller's own links, and the Share button
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"10a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

-- M's member link: J2 joined through it and never played anything, so it has
-- one join and no active joiner. This is the pair that would be identical if
-- active_7d were accidentally returning joins.
select public._probe_value(
  'my_member_link_counts',
  $sql$
    select l.joins::text || '/' || l.active_7d::text
      from public.my_member_link() l
  $sql$
);

-- M is not an artist, so there is nothing to show in a studio card. No rows,
-- not an error.
select public._probe_count(
  'my_artist_link_non_artist',
  $sql$ select 1 from public.my_artist_link() $sql$
);

-- AR's artist link: J1 joined through it AND played a track inside seven days,
-- so both counts are 1.
set local request.jwt.claims =
  '{"sub":"10a55555-0000-0000-0000-000000000005","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value(
  'my_artist_link_counts',
  $sql$
    select l.joins::text || '/' || l.active_7d::text
      from public.my_artist_link() l
  $sql$
);

-- A member looking at AR's public artist page gets a slug to share.
set local request.jwt.claims =
  '{"sub":"10a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value(
  'share_slug_for_member',
  $sql$
    select public.artist_share_slug('10a55555-0000-0000-0000-000000000005')
  $sql$
);

-- AI's artist link is switched off: null, so the button does not render.
select public._probe_value(
  'share_slug_inactive_link',
  $sql$
    select public.artist_share_slug('10a88888-0000-0000-0000-000000000008')
  $sql$
);

-- X has no profile, so is_member() is false and the answer is null — the
-- normal state for a non-member, not a failure.
set local request.jwt.claims =
  '{"sub":"10a44444-0000-0000-0000-000000000004","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value(
  'share_slug_for_outsider',
  $sql$
    select public.artist_share_slug('10a55555-0000-0000-0000-000000000005')
  $sql$
);

-- ---------------------------------------------------------------------------
-- 4. list_links()
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"10a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'list_as_member',
  $sql$ select * from public.list_links() $sql$
);

set local request.jwt.claims =
  '{"sub":"10a22222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

-- All three kinds are visible to a manager. Scoped to the fixtures so the
-- count does not depend on what else is in the database.
select public._probe_count(
  'list_kinds',
  $sql$
    select distinct l.kind
      from public.list_links() l
     where l.slug = 'ten-campaign'
        or l.label in ('Studio Ten', 'Quiet Ten', 'Member')
  $sql$
);

-- The filter argument narrows by kind.
select public._probe_count(
  'list_filtered_to_campaign',
  $sql$
    select 1 from public.list_links('campaign') l
     where l.kind <> 'campaign'
  $sql$
);

-- updated_at is returned so the screen can show that a decision was made about
-- a link. It is null until somebody touches one, which is the case here.
select public._probe_value(
  'list_returns_updated_at',
  $sql$
    select coalesce(l.updated_at::text, 'null-until-touched')
      from public.list_links('campaign') l
     where l.slug = 'ten-campaign'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 5. create_campaign_link()
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"10a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'create_as_member',
  $sql$
    select * from public.create_campaign_link('Nope', 'ten-nope', 10)
  $sql$
);

set local request.jwt.claims =
  '{"sub":"10a22222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value(
  'create_explicit_cap',
  $sql$
    select l.max_joins::text
      from public.create_campaign_link('Ten Explicit', 'ten-explicit', 42) l
  $sql$
);

-- Omitting the cap takes campaign_default_max_joins. Before the fix this
-- argument was mandatory and the stored default was unreachable.
select public._probe_value(
  'create_default_cap',
  $sql$
    select case
             when l.max_joins = (
               select f.v::integer from public._fixture f
                where f.k = 'campaign_default'
             ) then 'default'
             else 'other'
           end
      from public.create_campaign_link('Ten Default', 'ten-default') l
  $sql$
);

-- A manager typed this one deliberately, so a reserved word is refused rather
-- than quietly suffixed the way an artist slug is.
select public._probe(
  'create_reserved_slug',
  $sql$
    select * from public.create_campaign_link('Campus', 'campus', 10)
  $sql$
);

-- A duplicate surfaces the constraint rather than a custom code, so the app
-- can tell the manager which one fired.
select public._probe(
  'create_duplicate_slug',
  $sql$
    select * from public.create_campaign_link('Again', 'ten-explicit', 10)
  $sql$
);

select public._probe(
  'create_blank_label',
  $sql$
    select * from public.create_campaign_link('   ', 'ten-dupe', 10)
  $sql$
);

select public._probe(
  'create_bad_slug_shape',
  $sql$
    select * from public.create_campaign_link('Bad', 'Ten Spaces', 10)
  $sql$
);

select public._probe(
  'create_cap_too_high',
  $sql$
    select * from public.create_campaign_link('Huge', 'ten-huge', 5001)
  $sql$
);

-- The creating manager is recorded, and is NOT in the returned row.
reset role;

-- ten-default was created by a probe above, so its id can only be resolved
-- now. Sections 6 and 7 need it and, running as a client role, cannot look it
-- up themselves.
insert into public._fixture (k, v)
select 'ten_default_id', l.id::text
  from public.referral_links l
 where l.slug = 'ten-default';

select public._probe_count(
  'create_records_manager',
  $sql$
    select 1 from public.referral_links l
     where l.slug = 'ten-explicit'
       and l.updated_by = '10a22222-0000-0000-0000-000000000002'
       and l.updated_at is not null
  $sql$
);

-- ---------------------------------------------------------------------------
-- 6. set_link_active()
--
-- Deliberately broad: a manager may switch off ANY link, including a member's
-- own. That is the decision the accountability columns exist to make traceable
-- rather than to prevent.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"10a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'active_as_member',
  $sql$
    select * from public.set_link_active(
      (select f.v::uuid from public._fixture f where f.k = 'ten_campaign_id'),
      false
    )
  $sql$
);

set local request.jwt.claims =
  '{"sub":"10a22222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

-- M's member link, switched off by a manager who does not own it.
select public._probe_value(
  'active_off_members_link',
  $sql$
    select l.active::text
      from public.set_link_active(
        (select f.v::uuid from public._fixture f where f.k = 'm_member_link_id'),
        false
      ) l
  $sql$
);

select public._probe(
  'active_unknown_link',
  $sql$
    select * from public.set_link_active(
      '00000000-0000-0000-0000-0000000000ff', false
    )
  $sql$
);

select public._probe(
  'active_null_flag',
  $sql$
    select * from public.set_link_active(
      (select f.v::uuid from public._fixture f where f.k = 'ten_campaign_id'),
      null
    )
  $sql$
);

reset role;

select public._probe_count(
  'active_records_manager',
  $sql$
    select 1 from public.referral_links l
     where l.owner_id = '10a11111-0000-0000-0000-000000000001'
       and l.kind = 'member'
       and l.updated_by = '10a22222-0000-0000-0000-000000000002'
       and l.updated_at is not null
  $sql$
);

-- ---------------------------------------------------------------------------
-- 7. set_link_cap()
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"10a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'cap_as_member',
  $sql$
    select * from public.set_link_cap(
      (select f.v::uuid from public._fixture f where f.k = 'ten_campaign_id'),
      7
    )
  $sql$
);

set local request.jwt.claims =
  '{"sub":"10a22222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value(
  'cap_set_by_manager',
  $sql$
    select l.max_joins::text
      from public.set_link_cap(
        (select f.v::uuid from public._fixture f where f.k = 'ten_default_id'),
        7
      ) l
  $sql$
);

select public._probe(
  'cap_zero_refused',
  $sql$
    select * from public.set_link_cap(
      (select f.v::uuid from public._fixture f where f.k = 'ten_default_id'),
      0
    )
  $sql$
);

select public._probe(
  'cap_unknown_link',
  $sql$
    select * from public.set_link_cap(
      '00000000-0000-0000-0000-0000000000ff', 7
    )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 8. update_limits()
--
-- Admin only. A manager is refused: this is the asymmetry the file exists for.
--
-- Then the propagation. Before the call:
--   M's member link   = the member default   -> must move
--   G's member link   = 99, set by hand      -> must NOT move
--   AR's artist link  = the artist default   -> must move
--   ten-campaign      = the campaign default -> must NOT move, ever
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"10a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'limits_update_as_member',
  $sql$
    select public.update_limits(true, 5000, 2000, 40, 200, 600)
  $sql$
);

set local request.jwt.claims =
  '{"sub":"10a22222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

-- A manager may create and switch links, but not move the campus ceilings.
select public._probe(
  'limits_update_as_manager',
  $sql$
    select public.update_limits(true, 5000, 2000, 40, 200, 600)
  $sql$
);

set local request.jwt.claims =
  '{"sub":"10a33333-0000-0000-0000-000000000003","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'limits_invalid_value',
  $sql$
    select public.update_limits(true, 99999, 2000, 40, 200, 600)
  $sql$
);

-- The real change: member 25 -> 40, artist 150 -> 200, campaign 500 -> 600.
select public._probe(
  'limits_update_as_admin',
  $sql$
    select public.update_limits(true, 5000, 2000, 40, 200, 600)
  $sql$
);

reset role;

select public._probe_value(
  'propagate_member_default',
  $sql$
    select l.max_joins::text from public.referral_links l
     where l.owner_id = '10a11111-0000-0000-0000-000000000001'
       and l.kind = 'member'
  $sql$
);

select public._probe_value(
  'propagate_leaves_handset',
  $sql$
    select l.max_joins::text from public.referral_links l
     where l.owner_id = '10a22222-0000-0000-0000-000000000002'
       and l.kind = 'member'
  $sql$
);

select public._probe_value(
  'propagate_artist_default',
  $sql$
    select l.max_joins::text from public.referral_links l
     where l.owner_id = '10a55555-0000-0000-0000-000000000005'
       and l.kind = 'artist'
  $sql$
);

-- ten-campaign was parked on the OLD campaign default, so if campaign links
-- were propagated to it would now read 600. It must still read 500.
select public._probe_value(
  'propagate_skips_campaign',
  $sql$
    select l.max_joins::text from public.referral_links l
     where l.slug = 'ten-campaign'
  $sql$
);

-- The propagation must not have stamped updated_by across every link it moved:
-- those columns mean "somebody made a decision about this one link", and a
-- bulk change is recorded in app_settings.updated_at instead. AR's artist link
-- moved, and nobody has ever touched it individually.
select public._probe_value(
  'propagate_leaves_updated_by',
  $sql$
    select coalesce(l.updated_by::text, 'untouched')
      from public.referral_links l
     where l.owner_id = '10a55555-0000-0000-0000-000000000005'
       and l.kind = 'artist'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 9. set_terms_version()
--
-- Separate from update_limits() on purpose: bumping this sends every member
-- back through the consent interstitial, which is not a thing to do by
-- accident while raising a cap.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"10a22222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'terms_version_as_manager',
  $sql$ select public.set_terms_version('2027-01-final') $sql$
);

set local request.jwt.claims =
  '{"sub":"10a33333-0000-0000-0000-000000000003","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'terms_version_blank',
  $sql$ select public.set_terms_version('   ') $sql$
);

select public._probe_value(
  'terms_version_set',
  $sql$
    select (public.set_terms_version('2027-01-final')).terms_version
  $sql$
);

-- And the consequence: accept_terms() now demands the NEW string, so a client
-- still holding the old one is refused rather than recording consent against
-- text nobody showed it. This is the P0030 the join page has to reload on.
select public._probe(
  'old_version_now_refused',
  $sql$ select public.accept_terms('2026-11-draft', true) $sql$
);

-- ---------------------------------------------------------------------------
-- 10. No function in the feature returns a person's id
--
-- A catalog assertion, not a probe. It encodes the rule directly: owner_id and
-- updated_by are both ids, and a function that returns `table%rowtype` hands
-- back every column the table ever gains. Checking the declared result type
-- catches a future `returns public.referral_links` the moment it is written.
-- ---------------------------------------------------------------------------
reset role;

select public._probe_count(
  'no_person_id_returned',
  $sql$
    select p.proname
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in (
         'referral_link_status', 'redeem_referral', 'accept_terms',
         'my_member_link', 'my_artist_link', 'artist_share_slug',
         'create_campaign_link', 'set_link_active', 'set_link_cap',
         'list_links', 'get_limits', 'update_limits', 'set_terms_version'
       )
       and (pg_get_function_result(p.oid) like '%owner_id%'
            or pg_get_function_result(p.oid) like '%updated_by%'
            or pg_get_function_result(p.oid) like '%referral_links%'
            or pg_get_function_result(p.oid) like '%profiles%')
  $sql$
);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------

-- Evidence that the gating cases ran as the role their comments name. A TAP
-- diagnostic, not a test: it adds nothing to the plan.
insert into _tap (line)
select diag(
  'gating callers — member: '
  || coalesce((select coalesce(detail, '?') from public._role_probe
                where case_name = 'limits_update_as_member'), 'not recorded')
  || ' (want 10a11111-...-001) | manager: '
  || coalesce((select coalesce(detail, '?') from public._role_probe
                where case_name = 'limits_update_as_manager'), 'not recorded')
  || ' (want 10a22222-...-002) | admin: '
  || coalesce((select coalesce(detail, '?') from public._role_probe
                where case_name = 'limits_update_as_admin'), 'not recorded')
  || ' (want 10a33333-...-003)'
);

insert into _tap (line)
select diag(
  'propagation — member: '
  || coalesce((select outcome from public._role_probe
                where case_name = 'propagate_member_default'), '?')
  || ' handset: '
  || coalesce((select outcome from public._role_probe
                where case_name = 'propagate_leaves_handset'), '?')
  || ' artist: '
  || coalesce((select outcome from public._role_probe
                where case_name = 'propagate_artist_default'), '?')
  || ' campaign: '
  || coalesce((select outcome from public._role_probe
                where case_name = 'propagate_skips_campaign'), '?')
);

-- 1. Roles
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'member_is_manager'),
  'false',
  'a plain member is not a manager'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'manager_is_manager'),
  'true',
  'a manager is a manager'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'manager_is_admin'),
  'false',
  'a manager is NOT an admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'admin_is_manager'),
  'true',
  'an admin counts as a manager, so the manager surface is open to them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'admin_is_admin'),
  'true',
  'an admin is an admin'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'outsider_is_manager'),
  'false',
  'a signed-in user with no profile reads false rather than raising'
);

-- 2. get_limits
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'limits_as_member'),
  'P0026',
  'a plain member cannot read the limits'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'limits_as_manager'),
  'readable',
  'a manager can read the limits, which is what the admin screen renders'
);

-- 3. Own links and the Share button
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'my_member_link_counts'),
  '1/0',
  'a joiner who never played counts as a join but not as active'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'my_artist_link_non_artist'),
  '0',
  'my_artist_link returns no rows for a member who is not an artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'my_artist_link_counts'),
  '1/1',
  'a joiner who played within seven days counts as active'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'share_slug_for_member'),
  'studio-ten',
  'a member gets a shareable slug for an artist with an active link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'share_slug_inactive_link'),
  '<null>',
  'a switched-off artist link yields no share slug'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'share_slug_for_outsider'),
  '<null>',
  'a non-member gets null rather than an error'
);

-- 4. list_links
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'list_as_member'),
  'P0026',
  'a plain member cannot list the links'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'list_kinds'),
  '3',
  'a manager sees all three kinds of link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'list_filtered_to_campaign'),
  '0',
  'the kind filter returns nothing of any other kind'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'list_returns_updated_at'),
  'null-until-touched',
  'list_links returns updated_at, null until somebody touches the link'
);

-- 5. create_campaign_link
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'create_as_member'),
  'P0026',
  'a plain member cannot create a campaign link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'create_explicit_cap'),
  '42',
  'an explicit cap is honoured'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'create_default_cap'),
  'default',
  'omitting the cap falls back to campaign_default_max_joins'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'create_reserved_slug'),
  'P0033',
  'a reserved slug is refused outright, not suffixed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'create_duplicate_slug'),
  '23505',
  'a duplicate slug surfaces the unique constraint'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'create_blank_label'),
  'P0029',
  'a blank label is refused before the constraint sees it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'create_bad_slug_shape'),
  'P0029',
  'a slug with spaces and capitals is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'create_cap_too_high'),
  'P0029',
  'a cap above 5000 is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'create_records_manager'),
  '1',
  'the creating manager is recorded in updated_by'
);

-- 6. set_link_active
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'active_as_member'),
  'P0026',
  'a plain member cannot switch a link off'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'active_off_members_link'),
  'false',
  'a manager may switch off a link they do not own, including a member''s'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'active_unknown_link'),
  'P0028',
  'an unknown link id is refused as link_not_found'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'active_null_flag'),
  'P0029',
  'a null active flag is refused rather than treated as false'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'active_records_manager'),
  '1',
  'switching a link off records who did it and when'
);

-- 7. set_link_cap
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cap_as_member'),
  'P0026',
  'a plain member cannot change a link cap'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cap_set_by_manager'),
  '7',
  'a manager can set one link''s cap'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cap_zero_refused'),
  'P0029',
  'a cap of zero is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cap_unknown_link'),
  'P0028',
  'set_link_cap refuses an unknown link id'
);

-- 8. update_limits and the propagation
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'limits_update_as_member'),
  'P0027',
  'a plain member cannot change the campus limits'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'limits_update_as_manager'),
  'P0027',
  'a MANAGER cannot change the campus limits either — only an admin can'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'limits_invalid_value'),
  'P0029',
  'a max_members outside its range is refused before the write'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'limits_update_as_admin'),
  'ok',
  'an admin can change the campus limits'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'propagate_member_default'),
  '40',
  'a member link still on the old default moves to the new one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'propagate_leaves_handset'),
  '99',
  'a cap set by hand survives a change to the kind default'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'propagate_artist_default'),
  '200',
  'an artist link still on the old default moves too'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'propagate_skips_campaign'),
  '500',
  'a campaign link is never propagated to, even sitting on the old default'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'propagate_leaves_updated_by'),
  'untouched',
  'the propagation does not stamp updated_by across the links it moves'
);

-- 9. set_terms_version
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'terms_version_as_manager'),
  'P0027',
  'a manager cannot bump the terms version'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'terms_version_blank'),
  'P0032',
  'a blank terms version is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'terms_version_set'),
  '2027-01-final',
  'an admin can bump the terms version'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'old_version_now_refused'),
  'P0030',
  'after a bump, consent against the old version is refused'
);

-- 10. Counts only
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'no_person_id_returned'),
  '0',
  'no client-callable function in the feature returns a person''s id'
);

insert into _tap (line)
select * from finish();

-- The results. This raises on purpose: the message is the transcript, and the
-- exception aborts the transaction so nothing above is committed — including
-- the raised limits and the new terms version.
do $$
begin
  raise exception E'\n%',
    (select string_agg(line, E'\n' order by n) from _tap);
end
$$;
