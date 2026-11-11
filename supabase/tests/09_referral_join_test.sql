-- pgTAP: referral links — the join path and the caps (0016, 0017).
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: fixtures, probe table, temp table, and the app_settings
-- edits below. Nothing is kept. That RAISE is also how the results reach you:
-- the Supabase SQL Editor shows only the last statement's result, so every
-- assertion appends a line to a temp table and the exception message carries
-- the whole transcript.
--
-- The results appear as the text of a red error. Read it line by line; any
-- line starting "not ok" is a failure, and the line after it says which case.
--
-- MUST run inside a transaction, and here that is sharper than usual. This
-- file WRITES public.app_settings — it lowers max_members, max_joins_per_day
-- and a link's max_joins to make the caps reachable without creating six
-- hundred profiles. Run it without the leading `begin;` and those edits
-- COMMIT, leaving the campus configured to refuse everybody. It also uses
-- SET LOCAL ROLE, which outside a transaction is silently lost, so every
-- assertion would pass for the wrong reason.
--
-- What this file does NOT test:
--
--   * The self-referral branch in redeem_referral()
--     (`case when v_link.owner_id = v_uid then null else v_link.id end`) is
--     unreachable. Owning a link requires a profile, and redeem_referral()
--     refuses a caller who already has one with already_member long before it
--     reaches that line. It is defensive code with no path to it, and no test
--     here pretends otherwise.
--   * The 30-second status cache and the per-IP miss limit are app concerns.
--   * Whether the daily-cap query actually uses profiles_created_at_idx. That
--     is a planner question; `explain` output is not a stable assertion. What
--     is asserted is that lagos_day_start() returns the right instant, which
--     is the part a wrong answer would silently corrupt.

create extension if not exists pgtap with schema extensions;

-- Collects the TAP lines. The editor shows only the last statement, so each
-- assertion appends here and the final RAISE reads the whole table back.
create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(44);

-- ---------------------------------------------------------------------------
-- Fixtures
--
-- Members (profile rows, so each one gets a member link from the trigger):
--   P1  plain member, used for the member-link trigger cases
--   P2  artist "Kemi O."  -> expects the readable slug  kemi-o
--   P3  artist "Kemi O"   -> collides, expects          kemi-o-xxx
--   P4  artist "Admin"    -> reserved base, expects     admin-xxx
--   P5  member with NULL consent columns, for accept_terms()
--
-- Signed in, no profile (each can still join):
--   U1  joins successfully
--   U2  meets the link cap
--   U3  meets the campus cap
--   U4  meets the daily cap
--   U5  the consent and version refusals
--
-- referral_links are created by the 0016 triggers for P1-P5. The three test
-- links below are inserted directly as the owner: the status contract is what
-- is under test here, not create_campaign_link(), which belongs to test 10.
-- ---------------------------------------------------------------------------

-- Cleanup runs before the inserts and names only fixture ids. referral_links
-- goes FIRST: owner_id is ON DELETE SET NULL, so once the profiles are gone the
-- links can no longer be found by owner.
delete from public.referral_links
 where owner_id in (
   '09a11111-0000-0000-0000-000000000001',
   '09a22222-0000-0000-0000-000000000002',
   '09a33333-0000-0000-0000-000000000003',
   '09a44444-0000-0000-0000-000000000004',
   '09a55555-0000-0000-0000-000000000005'
 )
    or slug in ('test-campaign', 'test-inactive', 'test-full');

delete from public.artists where id in (
  '09a22222-0000-0000-0000-000000000002',
  '09a33333-0000-0000-0000-000000000003',
  '09a44444-0000-0000-0000-000000000004'
);

-- profiles cascade from auth.users (0001), so deleting the users is enough.
delete from auth.users where id in (
  '09a11111-0000-0000-0000-000000000001',
  '09a22222-0000-0000-0000-000000000002',
  '09a33333-0000-0000-0000-000000000003',
  '09a44444-0000-0000-0000-000000000004',
  '09a55555-0000-0000-0000-000000000005',
  '09b11111-0000-0000-0000-000000000011',
  '09b22222-0000-0000-0000-000000000012',
  '09b33333-0000-0000-0000-000000000013',
  '09b44444-0000-0000-0000-000000000014',
  '09b55555-0000-0000-0000-000000000015'
);

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   '09a11111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 'p1.member@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '09a22222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 'p2.kemi@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '09a33333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 'p3.kemi2@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '09a44444-0000-0000-0000-000000000004',
   'authenticated', 'authenticated', 'p4.admin@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '09a55555-0000-0000-0000-000000000005',
   'authenticated', 'authenticated', 'p5.old@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '09b11111-0000-0000-0000-000000000011',
   'authenticated', 'authenticated', 'kemi.o2@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '09b22222-0000-0000-0000-000000000012',
   'authenticated', 'authenticated', 'u2.capped@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '09b33333-0000-0000-0000-000000000013',
   'authenticated', 'authenticated', 'u3.campus@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '09b44444-0000-0000-0000-000000000014',
   'authenticated', 'authenticated', 'u4.daily@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '09b55555-0000-0000-0000-000000000015',
   'authenticated', 'authenticated', 'u5.consent@example.edu', '',
   now(), now(), now());

-- Each of these fires profiles_create_member_link (0016).
insert into public.profiles (id, display_name)
values
  ('09a11111-0000-0000-0000-000000000001', 'P One'),
  ('09a22222-0000-0000-0000-000000000002', 'P Two'),
  ('09a33333-0000-0000-0000-000000000003', 'P Three'),
  ('09a44444-0000-0000-0000-000000000004', 'P Four'),
  ('09a55555-0000-0000-0000-000000000005', 'P Five');

-- Each of these fires artists_create_artist_link (0016). Inserted in one
-- statement but evaluated row by row, so P3's name collides with P2's slug and
-- must take a suffix. The unique index on lower(btrim(artist_name)) is happy:
-- 'kemi o.' and 'kemi o' are different strings.
insert into public.artists (id, artist_name)
values
  ('09a22222-0000-0000-0000-000000000002', 'Kemi O.'),
  ('09a33333-0000-0000-0000-000000000003', 'Kemi O'),
  ('09a44444-0000-0000-0000-000000000004', 'Admin');

-- Three links the status cases need in known states. owner_id is null, which
-- is what a campaign link looks like once its creating manager is gone.
insert into public.referral_links (slug, kind, label, owner_id, max_joins, active)
values
  ('test-campaign', 'campaign', 'Freshers Week', null, 500, true),
  ('test-inactive', 'campaign', 'Switched Off',  null, 500, false),
  ('test-full',     'campaign', 'At The Cap',    null, 1,   true);

-- One join already recorded against test-full, so it is at its cap of 1.
update public.profiles
   set referred_by_link = (
         select l.id from public.referral_links l where l.slug = 'test-full'
       )
 where id = '09a55555-0000-0000-0000-000000000005';

-- P5 is the "member who predates consent" fixture. The trigger gave them a
-- link; the columns accept_terms() fills are explicitly left null.
update public.profiles
   set age_confirmed_at  = null,
       terms_accepted_at = null,
       terms_version     = null
 where id = '09a55555-0000-0000-0000-000000000005';

-- Sections 3 to 5 assume the campus and the day both have room, so the two
-- campus ceilings go to their maximum before anything is probed. Without this
-- the file would report differently on a database with a lot of profiles, or a
-- lot of profiles created today: every open link would read 'full' and the
-- status and success cases would fail for a reason that has nothing to do with
-- the code under test. Section 6 lowers them deliberately, one at a time.
update public.app_settings
   set max_members       = 5000,
       max_joins_per_day = 2000,
       signups_open      = true
 where id;

-- ---------------------------------------------------------------------------
-- Fixture lookups
--
-- Every value a probe needs that lives in a table no client role may read.
-- app_settings and referral_links carry no grants at all — the
-- 'tables_not_reachable' case below asserts exactly that — so a probe running
-- as anon or authenticated cannot select from either: it stops at 42501 before
-- it ever reaches the function under test. These values are therefore resolved
-- HERE, as the owner, and read back through a table the probe roles are
-- granted select on.
--
-- This is the "42501 before the constraint" trap in docs/SECURITY.md, lesson 3.
-- The first run of this file walked into it: seventeen probes passed a subquery
-- against app_settings, and all seventeen reported 42501 instead of the refusal
-- they were written to prove. A probe may only touch a locked table while the
-- role is reset to the owner.
-- ---------------------------------------------------------------------------
drop table if exists public._fixture;

create table public._fixture (k text primary key, v text not null);

grant select on public._fixture to anon, authenticated;

insert into public._fixture (k, v)
select 'terms_version', s.terms_version
  from public.app_settings s
 where s.id;

insert into public._fixture (k, v)
select 'p1_member_slug', l.slug
  from public.referral_links l
 where l.owner_id = '09a11111-0000-0000-0000-000000000001'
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
  -- exactly 'ok' or the five-character SQLSTATE. Recorded so a case that ran as
  -- the wrong user is visible in the report instead of having to be inferred
  -- from the outcome — claims are transaction-scoped, so a section that forgets
  -- to set them silently inherits the previous section's user.
  detail text
);

-- update is required by ON CONFLICT DO UPDATE below. Without it the upsert
-- would raise 42501 from inside the handler, which is the one place a handler
-- cannot protect itself.
grant insert, update, select on public._role_probe to anon, authenticated;

-- Records one probe's outcome, and never raises.
--
-- Two guarantees, because a PL/pgSQL exception handler only protects the block
-- it belongs to:
--
--   * the EXECUTE sits inside the block, so a refusal — redeem_referral raising
--     P0023, a missing grant raising 42501 — becomes data instead of aborting
--     the script;
--   * the recording upserts. An exception raised INSIDE an exception handler is
--     not caught by that same handler, so a bare INSERT here would be the one
--     line able to take the whole file down: a repeated case name would raise
--     23505 from the handler and escape. ON CONFLICT removes that possibility.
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
    -- The body is identical to the one below on purpose.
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

-- Records one scalar expression's text, for the cases that compare a value
-- rather than a count or an error code. Same handler discipline.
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
-- 1. The two triggers, and the slug rules
--
-- Run as the owner: these read referral_links, which has no grants at all, and
-- the point is what the triggers wrote, not who can see it.
-- ---------------------------------------------------------------------------
reset role;

select public._probe_count(
  'member_link_created',
  $sql$
    select 1 from public.referral_links l
     where l.owner_id = '09a11111-0000-0000-0000-000000000001'
       and l.kind = 'member'
  $sql$
);

-- The label must be the literal word, never the display name: a member link
-- exists so it can be shared without naming its owner.
select public._probe_value(
  'member_link_label',
  $sql$
    select l.label from public.referral_links l
     where l.owner_id = '09a11111-0000-0000-0000-000000000001'
       and l.kind = 'member'
  $sql$
);

-- Eight characters from random_slug()'s alphabet, which omits l, o, 0 and 1.
-- Length and alphabet in one expression, so a change to either fails here.
select public._probe_count(
  'member_slug_shape',
  $sql$
    select 1 from public.referral_links l
     where l.owner_id = '09a11111-0000-0000-0000-000000000001'
       and l.kind = 'member'
       and l.slug ~ '^[abcdefghijkmnpqrstuvwxyz23456789]{8}$'
  $sql$
);

-- "Kemi O." slugifies to kemi-o, which is free, so it is taken bare.
select public._probe_value(
  'artist_slug_readable',
  $sql$
    select l.slug from public.referral_links l
     where l.owner_id = '09a22222-0000-0000-0000-000000000002'
       and l.kind = 'artist'
  $sql$
);

-- "Kemi O" slugifies to the same base, which is now taken, so it gets the
-- three-character suffix rather than failing or overwriting.
select public._probe_count(
  'artist_slug_suffixed',
  $sql$
    select 1 from public.referral_links l
     where l.owner_id = '09a33333-0000-0000-0000-000000000003'
       and l.kind = 'artist'
       and l.slug ~ '^kemi-o-[abcdefghijkmnpqrstuvwxyz23456789]{3}$'
  $sql$
);

-- "Admin" slugifies to a RESERVED word. The base is free — no link owns
-- 'admin' — so only slug_is_reserved() stops it being taken bare.
select public._probe_count(
  'reserved_slug_not_bare',
  $sql$
    select 1 from public.referral_links l
     where l.owner_id = '09a44444-0000-0000-0000-000000000004'
       and l.kind = 'artist'
       and l.slug = 'admin'
  $sql$
);

select public._probe_count(
  'reserved_slug_suffixed',
  $sql$
    select 1 from public.referral_links l
     where l.owner_id = '09a44444-0000-0000-0000-000000000004'
       and l.kind = 'artist'
       and l.slug ~ '^admin-[abcdefghijkmnpqrstuvwxyz23456789]{3}$'
  $sql$
);

-- The artist link carries the artist's name as its label and the kind default
-- as its cap. Unlike a member link, an artist link is meant to be identifiable.
-- The cap is compared against app_settings rather than the literal 150, so the
-- case keeps working if the default is ever changed.
select public._probe_value(
  'artist_link_label',
  $sql$
    select l.label || '/' || case
             when l.max_joins = (
               select s.artist_link_max_joins from public.app_settings s where s.id
             ) then 'default'
             else 'other'
           end
      from public.referral_links l
     where l.owner_id = '09a22222-0000-0000-0000-000000000002'
       and l.kind = 'artist'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 2. The helpers and the tables are out of reach
--
-- Catalog checks rather than probes: has_*_privilege answers directly, and a
-- probe would only tell us a call failed, not that the grant is absent.
-- ---------------------------------------------------------------------------
select public._probe_count(
  'helpers_not_executable',
  $sql$
    select 1
      from (values
        ('random_slug(integer)'),
        ('slugify(text)'),
        ('slug_is_reserved(text)'),
        ('new_member_slug()'),
        ('new_artist_slug(text)'),
        ('lagos_day_start()')
      ) as f(sig)
     where has_function_privilege('authenticated', 'public.' || f.sig, 'execute')
        or has_function_privilege('anon', 'public.' || f.sig, 'execute')
  $sql$
);

select public._probe_count(
  'tables_not_reachable',
  $sql$
    select 1
      from (values ('referral_links'), ('app_settings')) as t(tbl)
     cross join (values ('select'), ('insert'), ('update'), ('delete')) as p(priv)
     where has_table_privilege('authenticated', 'public.' || t.tbl, p.priv)
        or has_table_privilege('anon', 'public.' || t.tbl, p.priv)
  $sql$
);

-- ---------------------------------------------------------------------------
-- 3. referral_link_status() as an anonymous visitor
--
-- This is the one function in the feature anon may call, because the join page
-- renders before any session exists.
-- ---------------------------------------------------------------------------
set local request.jwt.claims = '{"role":"anon"}';

reset role;
set local role anon;

select public._probe_value(
  'status_invalid',
  $sql$ select public.referral_link_status('no-such-slug') ->> 'status' $sql$
);

select public._probe_value(
  'status_member_open',
  $sql$
    select public.referral_link_status(
      (select f.v from public._fixture f where f.k = 'p1_member_slug')
    ) ->> 'status'
  $sql$
);

-- The whole point of a member link: the page can say somebody invited you
-- without saying who. The label is the literal string, never the display name.
select public._probe_value(
  'status_member_label',
  $sql$
    select public.referral_link_status(
      (select f.v from public._fixture f where f.k = 'p1_member_slug')
    ) ->> 'label'
  $sql$
);

-- An artist link does name itself: it is on a poster.
select public._probe_value(
  'status_artist_label',
  $sql$ select public.referral_link_status('kemi-o') ->> 'label' $sql$
);

-- A switched-off link reads closed, and shows no label at all — on a page with
-- nothing to do, the label would be the only thing disclosed.
select public._probe_value(
  'status_inactive',
  $sql$
    select public.referral_link_status('test-inactive') ->> 'status'
      || '/' ||
      coalesce(public.referral_link_status('test-inactive') ->> 'label', '<null>')
  $sql$
);

-- A link at its own max_joins reads full. test-full has a cap of 1 and one
-- join recorded against it.
select public._probe_value(
  'status_full',
  $sql$ select public.referral_link_status('test-full') ->> 'status' $sql$
);

-- The join page records consent against this exact string, so it has to be
-- readable before sign-in.
select public._probe_value(
  'status_terms_version',
  $sql$
    select case
             when public.referral_link_status('test-campaign') ->> 'terms_version'
                  = (select f.v from public._fixture f where f.k = 'terms_version')
             then 'matches'
             else 'differs'
           end
  $sql$
);

-- ---------------------------------------------------------------------------
-- 4. redeem_referral() refusals
-- ---------------------------------------------------------------------------

-- anon has no execute grant at all: the refusal is 42501, before any argument
-- is looked at. The role is set here rather than inherited from section 3,
-- because a section that relies on the previous one's identity is exactly how
-- a case ends up passing for the wrong reason.
set local request.jwt.claims = '{"role":"anon"}';

reset role;
set local role anon;

select public._probe(
  'redeem_as_anon',
  $sql$
    select public.redeem_referral('test-campaign', true, true, 'x')
  $sql$
);

-- Signed in as the authenticated ROLE but with no `sub` claim, so auth.uid()
-- is null. This is the shape a forged or truncated token takes.
set local request.jwt.claims = '{"role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'redeem_no_subject',
  $sql$
    select public.redeem_referral('test-campaign', true, true, 'x')
  $sql$
);

-- U5 is a real signed-in user with no profile: the state a magic-link visitor
-- is in when the callback runs.
set local request.jwt.claims =
  '{"sub":"09b55555-0000-0000-0000-000000000015","role":"authenticated"}';

reset role;
set local role authenticated;

-- Each consent box is required on its own, and `is not true` also rejects null.
select public._probe(
  'redeem_no_age',
  $sql$
    select public.redeem_referral(
      'test-campaign', false, true,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

select public._probe(
  'redeem_no_terms',
  $sql$
    select public.redeem_referral(
      'test-campaign', true, null,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

-- The version must match the one in force. A stale page is told to reload
-- rather than having its consent recorded against text nobody showed it.
select public._probe(
  'redeem_wrong_version',
  $sql$
    select public.redeem_referral(
      'test-campaign', true, true, 'not-the-version'
    )
  $sql$
);

-- A blank version cannot match either: app_settings.terms_version is
-- constrained non-blank, so there is no value of it that '' equals.
select public._probe(
  'redeem_blank_version',
  $sql$
    select public.redeem_referral('test-campaign', true, true, '   ')
  $sql$
);

select public._probe(
  'redeem_unknown_slug',
  $sql$
    select public.redeem_referral(
      'no-such-slug', true, true,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

select public._probe(
  'redeem_inactive_link',
  $sql$
    select public.redeem_referral(
      'test-inactive', true, true,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

-- P1 already has a profile. Refused before the link is even looked up.
set local request.jwt.claims =
  '{"sub":"09a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'redeem_already_member',
  $sql$
    select public.redeem_referral(
      'test-campaign', true, true,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

-- ---------------------------------------------------------------------------
-- 5. A successful join
--
-- U1's email is kemi.o2@example.edu, so the display name derivation
-- ("kemi.o2" -> "Kemi O") is exercised at the same time.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"09b11111-0000-0000-0000-000000000011","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'redeem_success',
  $sql$
    select public.redeem_referral(
      'test-campaign', true, true,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

reset role;

-- The link that was used is recorded on the profile. This is the only place the
-- association lives, and it is read by counting, never by listing.
select public._probe_count(
  'join_records_link',
  $sql$
    select 1
      from public.profiles p
      join public.referral_links l on l.id = p.referred_by_link
     where p.id = '09b11111-0000-0000-0000-000000000011'
       and l.slug = 'test-campaign'
  $sql$
);

-- Consent is stored with a timestamp AND the version, so a later change to the
-- text stays distinguishable from this acceptance.
select public._probe_count(
  'join_records_consent',
  $sql$
    select 1
      from public.profiles p
     where p.id = '09b11111-0000-0000-0000-000000000011'
       and p.age_confirmed_at is not null
       and p.terms_accepted_at is not null
       and p.terms_version
           = (select f.v from public._fixture f where f.k = 'terms_version')
  $sql$
);

-- The new member gets their own member link, because the trigger fires on the
-- INSERT redeem_referral() performs and does not care how the row arrived.
select public._probe_count(
  'join_creates_member_link',
  $sql$
    select 1 from public.referral_links l
     where l.owner_id = '09b11111-0000-0000-0000-000000000011'
       and l.kind = 'member'
  $sql$
);

-- The derived display name never stores or returns the address it came from.
select public._probe_value(
  'join_display_name',
  $sql$
    select p.display_name from public.profiles p
     where p.id = '09b11111-0000-0000-0000-000000000011'
  $sql$
);

-- ---------------------------------------------------------------------------
-- 6. The three caps
--
-- Each is reached by lowering the ceiling rather than by creating hundreds of
-- profiles. The order of the checks inside redeem_referral() is link cap, then
-- campus, then day, so each section has to leave the other two slack or it
-- would prove the wrong refusal.
--
-- These are direct writes to app_settings as the owner. update_limits() is
-- test 10's subject; here the settings are a fixture.
-- ---------------------------------------------------------------------------
reset role;

-- Plenty of room campus-wide and today, so only the link's own cap can bite.
update public.app_settings
   set max_members = 5000, max_joins_per_day = 2000, signups_open = true
 where id;

set local request.jwt.claims =
  '{"sub":"09b22222-0000-0000-0000-000000000012","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'cap_link_full',
  $sql$
    select public.redeem_referral(
      'test-full', true, true,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

-- Campus cap: set max_members to exactly the current headcount, so the next
-- join is one too many. The link used has a cap of 500 and is nowhere near it.
reset role;

update public.app_settings
   set max_members = (select count(*)::integer from public.profiles),
       max_joins_per_day = 2000
 where id;

set local request.jwt.claims =
  '{"sub":"09b33333-0000-0000-0000-000000000013","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'cap_campus_full',
  $sql$
    select public.redeem_referral(
      'test-campaign', true, true,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

-- Daily cap: campus room restored, and the day's allowance set to the number
-- of profiles created since the start of the current Africa/Lagos day. Every
-- fixture above was created with now(), so they all count.
reset role;

update public.app_settings
   set max_members = 5000,
       max_joins_per_day = (
         select count(*)::integer
           from public.profiles p
          where p.created_at >= public.lagos_day_start()
            and p.created_at < public.lagos_day_start() + interval '1 day'
       )
 where id;

set local request.jwt.claims =
  '{"sub":"09b44444-0000-0000-0000-000000000014","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'cap_daily_full',
  $sql$
    select public.redeem_referral(
      'test-campaign', true, true,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

-- The kill switch. Checked before the caps, so the ceilings go back up first:
-- otherwise a pass here would not prove which refusal fired.
reset role;

update public.app_settings
   set max_members = 5000, max_joins_per_day = 2000, signups_open = false
 where id;

-- U4 again, named explicitly rather than inherited: their join was refused by
-- the daily cap, so the refusal rolled back inside the function and they still
-- have no profile.
set local request.jwt.claims =
  '{"sub":"09b44444-0000-0000-0000-000000000014","role":"authenticated"}';

set local role authenticated;

select public._probe(
  'signups_closed',
  $sql$
    select public.redeem_referral(
      'test-campaign', true, true,
      (select f.v from public._fixture f where f.k = 'terms_version')
    )
  $sql$
);

-- And the same switch makes an otherwise-open link read closed to a visitor,
-- which is what the join page renders from.
reset role;
set local role anon;

select public._probe_value(
  'status_signups_closed',
  $sql$ select public.referral_link_status('test-campaign') ->> 'status' $sql$
);

reset role;

update public.app_settings set signups_open = true where id;

-- ---------------------------------------------------------------------------
-- 7. lagos_day_start()
--
-- Asserted as a property rather than against a literal, because the right
-- answer depends on when the test runs. Two things must hold: it is in the
-- past or now, and it is exactly midnight on the Lagos clock. A UTC-based
-- implementation would fail the second for the hour after Lagos midnight,
-- which is precisely the window the daily cap is meant to cover.
-- ---------------------------------------------------------------------------
select public._probe_value(
  'lagos_day_start_shape',
  $sql$
    select case
             when public.lagos_day_start() <= now()
              and to_char(
                    public.lagos_day_start() at time zone 'Africa/Lagos',
                    'HH24:MI:SS'
                  ) = '00:00:00'
             then 'midnight-and-past'
             else 'wrong'
           end
  $sql$
);

-- ---------------------------------------------------------------------------
-- 8. accept_terms()
--
-- For the members who were already here. 0016 adds the consent columns as
-- nullable because nobody asked these people anything.
-- ---------------------------------------------------------------------------
set local request.jwt.claims = '{"role":"anon"}';

reset role;
set local role anon;

select public._probe(
  'accept_as_anon',
  $sql$ select public.accept_terms('x', true) $sql$
);

-- U2 never joined: no profile, so nothing to accept against. It must refuse
-- rather than create one — joining is redeem_referral()'s job, with a link and
-- a cap check.
set local request.jwt.claims =
  '{"sub":"09b22222-0000-0000-0000-000000000012","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'accept_not_a_member',
  $sql$
    select public.accept_terms(
      (select f.v from public._fixture f where f.k = 'terms_version'), true
    )
  $sql$
);

-- P5 is the member with null consent columns.
set local request.jwt.claims =
  '{"sub":"09a55555-0000-0000-0000-000000000005","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe(
  'accept_no_age',
  $sql$
    select public.accept_terms(
      (select f.v from public._fixture f where f.k = 'terms_version'), false
    )
  $sql$
);

select public._probe(
  'accept_wrong_version',
  $sql$ select public.accept_terms('not-the-version', true) $sql$
);

select public._probe(
  'accept_success',
  $sql$
    select public.accept_terms(
      (select f.v from public._fixture f where f.k = 'terms_version'), true
    )
  $sql$
);

-- Idempotent: a double-tap or a re-mounted form must not become an error page.
select public._probe(
  'accept_again',
  $sql$
    select public.accept_terms(
      (select f.v from public._fixture f where f.k = 'terms_version'), true
    )
  $sql$
);

reset role;

select public._probe_count(
  'accept_records_consent',
  $sql$
    select 1
      from public.profiles p
     where p.id = '09a55555-0000-0000-0000-000000000005'
       and p.age_confirmed_at is not null
       and p.terms_accepted_at is not null
       and p.terms_version
           = (select f.v from public._fixture f where f.k = 'terms_version')
  $sql$
);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------

-- Evidence that the refusal cases ran as the user their comments name. A TAP
-- diagnostic, not a test: it adds nothing to the plan.
insert into _tap (line)
select diag(
  'callers — already_member: '
  || coalesce(
       (select coalesce(detail, 'no detail') from public._role_probe
         where case_name = 'redeem_already_member'),
       'not recorded')
  || ' (want 09a11111-0000-0000-0000-000000000001) | success: '
  || coalesce(
       (select coalesce(detail, 'no detail') from public._role_probe
         where case_name = 'redeem_success'),
       'not recorded')
  || ' (want 09b11111-0000-0000-0000-000000000011)'
);

insert into _tap (line)
select diag(
  'caps — link: '
  || coalesce((select outcome from public._role_probe where case_name = 'cap_link_full'), '?')
  || ' campus: '
  || coalesce((select outcome from public._role_probe where case_name = 'cap_campus_full'), '?')
  || ' daily: '
  || coalesce((select outcome from public._role_probe where case_name = 'cap_daily_full'), '?')
);

-- 1. Triggers and slugs
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'member_link_created'),
  '1',
  'a new profile gets exactly one member link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'member_link_label'),
  'Member',
  'a member link is labelled "Member", never the owner''s display name'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'member_slug_shape'),
  '1',
  'a member slug is 8 characters from the alphabet without l, o, 0 or 1'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'artist_slug_readable'),
  'kemi-o',
  'an artist slug is the readable base when it is free'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'artist_slug_suffixed'),
  '1',
  'a colliding artist name keeps the base and takes a three-character suffix'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'reserved_slug_not_bare'),
  '0',
  'a reserved word is never taken as a bare artist slug'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'reserved_slug_suffixed'),
  '1',
  'a reserved base is suffixed instead of refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'artist_link_label'),
  'Kemi O./default',
  'an artist link carries the artist name and the kind default cap'
);

-- 2. Reach
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'helpers_not_executable'),
  '0',
  'no slug or day helper is executable by anon or authenticated'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tables_not_reachable'),
  '0',
  'referral_links and app_settings carry no privilege for anon or authenticated'
);

-- 3. Status contract
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'status_invalid'),
  'invalid',
  'an unknown slug reads invalid'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'status_member_open'),
  'open',
  'a member link with room reads open to an anonymous visitor'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'status_member_label'),
  'a member',
  'a member link never discloses whose it is'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'status_artist_label'),
  'Kemi O.',
  'an artist link does name itself'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'status_inactive'),
  'closed/<null>',
  'a switched-off link reads closed and shows no label'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'status_full'),
  'full',
  'a link at its own cap reads full'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'status_terms_version'),
  'matches',
  'the status carries the terms version consent will be recorded against'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'status_signups_closed'),
  'closed',
  'signups_open false makes an otherwise-open link read closed'
);

-- 4. Refusals
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_as_anon'),
  '42501',
  'anon has no execute privilege on redeem_referral'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_no_subject'),
  '28000',
  'a token with no subject is refused as not_authenticated'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_no_age'),
  'P0023',
  'the age box is required'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_no_terms'),
  'P0023',
  'the terms box is required, and null is not consent'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_wrong_version'),
  'P0030',
  'a terms version other than the one in force is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_blank_version'),
  'P0030',
  'a blank terms version cannot match the version in force'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_unknown_slug'),
  'P0017',
  'an unknown slug is refused as referral_invalid'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_inactive_link'),
  'P0018',
  'a switched-off link is refused as referral_inactive'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_already_member'),
  'P0024',
  'an existing member is refused as already_member'
);

-- 5. Success
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'redeem_success'),
  'ok',
  'a signed-in visitor with no profile joins through an open link'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'join_records_link'),
  '1',
  'the joining profile records the link it came through'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'join_records_consent'),
  '1',
  'the join records both consent timestamps and the version in force'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'join_creates_member_link'),
  '1',
  'a member who joined through a link gets a member link of their own'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'join_display_name'),
  'Kemi O',
  'the display name is derived from the address without storing it'
);

-- 6. Caps
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cap_link_full'),
  'P0019',
  'a link at its own max_joins refuses the next joiner'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cap_campus_full'),
  'P0021',
  'the campus max_members refuses a joiner even on a link with room'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cap_daily_full'),
  'P0022',
  'the daily allowance refuses a joiner with both other ceilings slack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'signups_closed'),
  'P0020',
  'signups_open false refuses the join before any cap is counted'
);

-- 7. The day boundary
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'lagos_day_start_shape'),
  'midnight-and-past',
  'lagos_day_start() is midnight on the Lagos clock and not in the future'
);

-- 8. accept_terms
insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'accept_as_anon'),
  '42501',
  'anon has no execute privilege on accept_terms'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'accept_not_a_member'),
  'P0031',
  'accept_terms refuses a caller with no profile instead of creating one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'accept_no_age'),
  'P0023',
  'accept_terms requires the age confirmation'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'accept_wrong_version'),
  'P0030',
  'accept_terms refuses a version other than the one in force'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'accept_success'),
  'ok',
  'an existing member with null consent columns can accept'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'accept_again'),
  'ok',
  'accept_terms is idempotent'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'accept_records_consent'),
  '1',
  'accepting fills both timestamps and the version for an existing member'
);

insert into _tap (line)
select * from finish();

-- The results. This raises on purpose: the message is the transcript, and the
-- exception aborts the transaction so nothing above is committed — including
-- every app_settings edit section 6 made.
do $$
begin
  raise exception E'\n%',
    (select string_agg(line, E'\n' order by n) from _tap);
end
$$;
