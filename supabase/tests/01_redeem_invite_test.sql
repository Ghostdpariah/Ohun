-- pgTAP: redeem_invite core behaviour.
--
-- Run in the Supabase SQL editor:
--
--   begin;
--   <paste this whole file>
--
-- The leading `begin;` is still required -- without it every statement
-- autocommits and the fixtures survive -- but the file now ENDS WITH ROLLBACK,
-- so you do not type that half yourself. Tests 04-08 self-close a different
-- way: they end by raising, which aborts the transaction.

create extension if not exists pgtap with schema extensions;

set search_path = public, extensions;

select plan(15);

-- Fixtures: two verified users, one unused code.
delete from public.invites where code in ('OHUN-TEST-TEST-TEST');

delete from auth.users
where id in (
  '11111111-1111-1111-1111-111111111111',
  '22222222-2222-2222-2222-222222222222'
);

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  (
    '00000000-0000-0000-0000-000000000000',
    '11111111-1111-1111-1111-111111111111',
    'authenticated', 'authenticated', 'kemi.o@example.edu', '',
    now(), now(), now()
  ),
  (
    '00000000-0000-0000-0000-000000000000',
    '22222222-2222-2222-2222-222222222222',
    'authenticated', 'authenticated', 'tobi@example.edu', '',
    now(), now(), now()
  );

insert into public.invites (code, is_bootstrap)
values ('OHUN-TEST-TEST-TEST', true);

-- Act as the first user for the happy path.
set local request.jwt.claims =
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}';

select ok(
  public.invite_is_redeemable('OHUN-TEST-TEST-TEST'),
  'unused code reports as redeemable'
);

select lives_ok(
  $$select public.redeem_invite('OHUN-TEST-TEST-TEST')$$,
  'valid code redeems without error'
);

select is(
  (select count(*)::int from public.profiles
    where id = '11111111-1111-1111-1111-111111111111'),
  1,
  'profile row created for the redeeming user'
);

select is(
  (select used_by from public.invites where code = 'OHUN-TEST-TEST-TEST'),
  '11111111-1111-1111-1111-111111111111'::uuid,
  'invite marked as used by that user'
);

select is(
  (select count(*)::int from public.invites
    where created_by = '11111111-1111-1111-1111-111111111111'),
  3,
  'three new invite codes issued to the new member'
);

select is(
  (select count(*)::int from public.invites
    where created_by = '11111111-1111-1111-1111-111111111111'
      and code ~ '^OHUN(-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}){3}$'),
  3,
  'issued codes match the app regex OHUN-XXXX-XXXX-XXXX'
);

-- The generator itself, independent of redemption: 20 fresh codes must all
-- satisfy the same regex the server action validates against.
select is(
  (
    select count(*)::int
    from generate_series(1, 20) as g
    cross join lateral (
      select public.generate_invite_code() as candidate
    ) as generated
    where generated.candidate !~ '^OHUN(-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}){3}$'
  ),
  0,
  'generate_invite_code output always matches the app regex'
);

select is(
  (select count(*)::int from public.invites
    where created_by = '11111111-1111-1111-1111-111111111111'
      and is_bootstrap),
  0,
  'issued codes are ordinary member invites, not bootstrap'
);

select is(
  (select is_admin from public.profiles
    where id = '11111111-1111-1111-1111-111111111111'),
  false,
  'the app never auto-promotes the first user to admin'
);

select ok(
  not public.invite_is_redeemable('OHUN-TEST-TEST-TEST'),
  'used code no longer reports as redeemable'
);

-- The atomic claim itself: a second claim on the same code updates zero rows.
-- This is exactly what a concurrent caller sees once the row lock is released,
-- and it uses the same predicate as redeem_invite: used_at is null.
select is(
  (
    with claimed as (
      update public.invites
         set used_by = '22222222-2222-2222-2222-222222222222',
             used_at = now()
       where code = 'OHUN-TEST-TEST-TEST'
         and used_at is null
      returning 1
    )
    select count(*)::int from claimed
  ),
  0,
  'a second claim on the same code matches no rows'
);

-- Already a member: refuse and let the transaction roll back. Nothing is
-- released by hand, and no extra codes are issued.
--
-- Not throws_ok() here. pgTAP's throws_ok catches with WHEN OTHERS, and OTHERS
-- does not cover ASSERT_FAILURE — which is exactly what SQLSTATE P0004 is.
-- redeem_invite() raises already_member with P0004, so the exception would
-- escape the assertion and abort the whole script instead of reporting a
-- result. (The P0003 and P0002 cases below are fine: OTHERS does catch those.)
--
-- _raised() returns the SQLSTATE and message as text so the case can be
-- asserted with is(). Its two handlers are identical on purpose:
-- assert_failure is listed separately only because OTHERS will not match it.
create or replace function public._raised(p_sql text)
returns text
language plpgsql
security invoker
set search_path = ''
as $$
begin
  execute p_sql;
  return 'ok';
exception
  when assert_failure then
    return sqlstate || ' ' || sqlerrm;
  when others then
    return sqlstate || ' ' || sqlerrm;
end;
$$;

select is(
  public._raised($$select public.redeem_invite('OHUN-TEST-TEST-TEST')$$),
  'P0004 already_member',
  'a user who already has a profile is refused'
);

select is(
  (select count(*)::int from public.invites
    where created_by = '11111111-1111-1111-1111-111111111111'),
  3,
  'the refused retry issued no additional codes'
);

-- A different person tries the same code.
set local request.jwt.claims =
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}';

select throws_ok(
  $$select public.redeem_invite('OHUN-TEST-TEST-TEST')$$,
  'P0003',
  'invite_already_used',
  'already-used code is rejected for another user'
);

select throws_ok(
  $$select public.redeem_invite('OHUN-NOPE-NOPE-NOPE')$$,
  'P0002',
  'invite_not_found',
  'unknown code is rejected'
);

-- invites.used_by is DEFERRABLE INITIALLY DEFERRED (0005) because the claim
-- runs before the profile exists. Force the check now, inside the transaction,
-- so a broken reference fails this test instead of going unnoticed until the
-- rollback discards it.
set constraints all immediate;

select * from finish();

-- Discards the fixtures: the two auth.users rows, the test invite, and any
-- profile redeem_invite() created. Nothing in this file is meant to survive.
rollback;
