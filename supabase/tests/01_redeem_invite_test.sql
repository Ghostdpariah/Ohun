-- pgTAP: redeem_invite core behaviour.
-- Run with:  supabase test db
--
-- Covers: valid code, already-used code, unknown code, and the idempotent
-- retry that a double submit or a twice-opened magic link produces.

begin;

select plan(10);

-- Fixtures. auth.users is Supabase-managed; inserting directly is the usual
-- way to fabricate verified users in a database test.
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

insert into public.invites (code) values ('OHUN-TEST');

-- Act as the first user for the happy path.
set local request.jwt.claims =
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}';

select ok(
  public.invite_is_redeemable('OHUN-TEST'),
  'unused code reports as redeemable'
);

select lives_ok(
  $$select public.redeem_invite('OHUN-TEST')$$,
  'valid code redeems without error'
);

select is(
  (select count(*)::int from public.profiles
    where id = '11111111-1111-1111-1111-111111111111'),
  1,
  'profile row created for the redeeming user'
);

select is(
  (select used_by from public.invites where code = 'OHUN-TEST'),
  '11111111-1111-1111-1111-111111111111'::uuid,
  'invite marked as used by that user'
);

select is(
  (select count(*)::int from public.invites
    where created_by = '11111111-1111-1111-1111-111111111111'),
  3,
  'three new invite codes issued to the new member'
);

select ok(
  not public.invite_is_redeemable('OHUN-TEST'),
  'used code no longer reports as redeemable'
);

-- Double submit by the same person: success, but no extra codes.
select lives_ok(
  $$select public.redeem_invite('OHUN-TEST')$$,
  'same user retrying the same code is idempotent'
);

select is(
  (select count(*)::int from public.invites
    where created_by = '11111111-1111-1111-1111-111111111111'),
  3,
  'retry did not issue additional codes'
);

-- A different person tries the same code.
set local request.jwt.claims =
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}';

select throws_ok(
  $$select public.redeem_invite('OHUN-TEST')$$,
  'P0003',
  'invite_already_used',
  'already-used code is rejected for another user'
);

select throws_ok(
  $$select public.redeem_invite('OHUN-NOPE')$$,
  'P0002',
  'invite_not_found',
  'unknown code is rejected'
);

select * from finish();

rollback;
