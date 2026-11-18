-- pgTAP: 0037, OAU verification, the About-you fields and what shows them.
--
-- Run it AFTER 0037 is applied (and after 0033, 0035 and 0036), as `begin;` plus this
-- file, in the SQL editor with "Run without RLS". It ends by raising on purpose, which
-- prints the report and rolls everything back (docs/WORKFLOW.md). It replaces the key
-- hash in private.notify_key inside the transaction; the rollback puts the real one
-- back.
--
-- What it proves
--   THE FIELDS
--   * a member can edit course, level, music_skills and the prompt with their own
--     session, and cannot write oau_verified_at (no column privilege).
--   * every closed set and length refuses what it should (23514): a level outside the
--     list, five skills, an unknown skill, a repeated skill, a course of 61
--     characters, blank or with a control character, an unknown prompt, a prompt with
--     no answer and an answer with no prompt, an answer of 121 characters or blank.
--     Clearing everything back to nothing is allowed.
--   THE FLOW
--   * request_oau_code() answers only to the server key (a wrong, null or empty key is
--     server_key_invalid, P0073), refuses malformed hashes and masks (22023), a member
--     who is not in good standing (P0031), signed out, and a member already verified
--     (P0074); enforces 60 seconds between codes (P0075); a new code replaces the old
--     one, which then stops working; and says nothing about whether the email is used.
--   * verify_oau_code() counts wrong attempts (returns, never raises), locks after
--     five, refuses even the right code once locked, expires after 10 minutes, and
--     marks the profile verified on the right code, recording only the email HASH.
--   * ONE STUDENT EMAIL, ONE ACCOUNT: the same email hash cannot verify a second
--     account ('taken'); a SUSPENDED account does not free it; DELETING the account
--     does, and another account can then verify with it.
--   * no plain email can be stored: the two tables have no column for one; neither
--     table has any client privilege; RLS is on; the constraints on hashes, the mask
--     and the attempt counter hold.
--   * my_oau_status() says verified or pending with only the MASKED address.
--   * the rate-limit buckets oau_code (per member) and oau_email (per student email
--     hash) work, stop at their limits, are independent of each other, and were added
--     to the guard AND the table CHECK together; the other buckets and the closed guard
--     still work.
--   WHAT PEOPLE SEE
--   * my_matches(): a verified candidate scores exactly 2 more than an otherwise
--     identical one and ranks above it; a verified candidate with NO shared music is
--     still not in the stack; the six new columns are right; the return type is the
--     one promised. match_detail() and my_connections() return the same six columns.
--   * artist_oau_verified(): true for a verified artist, false for an unverified, a
--     suspended and an unknown one, refused to a non-member.
--   * export_my_data() gains the five fields and oau_verified_at in the profile
--     section, keeps its top-level sections, and contains no 64-hex string, no
--     student address and no mask.
--
-- Not covered
--   * That a code email is SENT, and the domain, plus-sign and rate-limit rules the
--     app applies before it asks the database. App side, after this is approved.
--   * The 10-minute and 60-second clocks running in real time: the test moves the
--     stored timestamps instead.
--   * The 50-row cap on a stack: the T24 candidates compete with whoever else is in
--     the development database, so the ranking assertions filter to T24 names and
--     need the database to have fewer than about 45 other candidates scoring above 7.
--
-- Plan: 106.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(106);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   VW   the viewer: Afrobeats, one pinned song, a photo for everyone
--   C1   a VERIFIED candidate with every About-you field, the same genre and song
--   C2   an unverified candidate with the same genre and song, nothing else
--   C3   a verified candidate with NOTHING in common with VW
--   V1 V2 V3   three members who go through verification
--   SUSP a suspended member
--   N    signed in with no profile
--   AR   a verified artist   AR2  a verified SUSPENDED artist   AR3  an unverified artist
-- ---------------------------------------------------------------------------
delete from auth.users where id in ('24a00001-0000-0000-0000-000000000001', '24a00002-0000-0000-0000-000000000002', '24a00003-0000-0000-0000-000000000003', '24a00004-0000-0000-0000-000000000004', '24a00005-0000-0000-0000-000000000005', '24a00006-0000-0000-0000-000000000006', '24a00007-0000-0000-0000-000000000007', '24a00008-0000-0000-0000-000000000008', '24a00009-0000-0000-0000-000000000009', '24a0000a-0000-0000-0000-00000000000a', '24a0000b-0000-0000-0000-00000000000b', '24a0000c-0000-0000-0000-00000000000c');

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '24a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't24.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't24.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't24.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't24.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't24.5@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a00006-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 't24.6@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a00007-0000-0000-0000-000000000007', 'authenticated', 'authenticated', 't24.7@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a00008-0000-0000-0000-000000000008', 'authenticated', 'authenticated', 't24.8@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a00009-0000-0000-0000-000000000009', 'authenticated', 'authenticated', 't24.9@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a0000a-0000-0000-0000-00000000000a', 'authenticated', 'authenticated', 't24.10@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a0000b-0000-0000-0000-00000000000b', 'authenticated', 'authenticated', 't24.11@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '24a0000c-0000-0000-0000-00000000000c', 'authenticated', 'authenticated', 't24.12@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, is_admin, suspended_at)
values
  ('24a00001-0000-0000-0000-000000000001', 'T24 Viewer', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('24a00002-0000-0000-0000-000000000002', 'T24 Verified Cand', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('24a00003-0000-0000-0000-000000000003', 'T24 Plain Cand', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('24a00004-0000-0000-0000-000000000004', 'T24 Verified NoMusic', true, array['Gospel']::text[], '{}'::text[], false, false, null),
  ('24a00005-0000-0000-0000-000000000005', 'T24 Verifier One', true, array[]::text[], '{}'::text[], false, false, null),
  ('24a00006-0000-0000-0000-000000000006', 'T24 Verifier Two', true, array[]::text[], '{}'::text[], false, false, null),
  ('24a00007-0000-0000-0000-000000000007', 'T24 Verifier Three', true, array[]::text[], '{}'::text[], false, false, null),
  ('24a00008-0000-0000-0000-000000000008', 'T24 Suspended', true, array[]::text[], '{}'::text[], false, false, now()),
  ('24a0000a-0000-0000-0000-00000000000a', 'T24 Artist Verified', true, array[]::text[], '{}'::text[], false, false, null),
  ('24a0000b-0000-0000-0000-00000000000b', 'T24 Artist Suspended', true, array[]::text[], '{}'::text[], false, false, now()),
  ('24a0000c-0000-0000-0000-00000000000c', 'T24 Artist Plain', true, array[]::text[], '{}'::text[], false, false, null);

-- As the owner, because a member cannot write oau_verified_at.
update public.profiles
   set oau_verified_at = now(),
       course = 'T24 Course', level = '300L',
       music_skills = array['Produce', 'Keys']::text[],
       prompt_key = 'party_song', prompt_answer = 'T24 answer'
 where id = '24a00002-0000-0000-0000-000000000002';

update public.profiles set oau_verified_at = now() where id in ('24a00004-0000-0000-0000-000000000004', '24a0000a-0000-0000-0000-00000000000a', '24a0000b-0000-0000-0000-00000000000b');

update public.profiles set course = 'T24 V3 Course' where id = '24a00007-0000-0000-0000-000000000007';

insert into public.profile_photos (user_id, position, visibility)
values ('24a00001-0000-0000-0000-000000000001', 1, 'everyone'), ('24a00002-0000-0000-0000-000000000002', 1, 'everyone'), ('24a00003-0000-0000-0000-000000000003', 1, 'everyone'), ('24a00004-0000-0000-0000-000000000004', 1, 'everyone');

insert into public.pinned_songs (user_id, position, title, artist)
values
  ('24a00001-0000-0000-0000-000000000001', 1, 'T24 Shared Song', 'T24 Singer'),
  ('24a00002-0000-0000-0000-000000000002', 1, 'T24 Shared Song', 'T24 Singer'),
  ('24a00003-0000-0000-0000-000000000003', 1, 'T24 Shared Song', 'T24 Singer');

insert into public.artists (id, artist_name)
values ('24a0000a-0000-0000-0000-00000000000a', 'T24 Act One'), ('24a0000b-0000-0000-0000-00000000000b', 'T24 Act Two'), ('24a0000c-0000-0000-0000-00000000000c', 'T24 Act Three');

-- The key. The plaintext is in this file only; the database stores the hash.
insert into private.notify_key (singleton, key_hash)
values (true, encode(sha256(convert_to('t24-not-a-real-key', 'UTF8')), 'hex'))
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


create or replace function public._xj(p_k text)
returns jsonb
language sql
stable
as $$ select v::jsonb from public._fixture where k = p_k $$;

grant execute on function public._xj(text) to anon, authenticated;
set local request.jwt.claims =
  '{"sub":"24a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('f_ok', $sql$
  update public.profiles set course = 'T24 Viewer Course', level = '400L', music_skills = array['Sing', 'Rap']::text[], prompt_key = 'teach_me', prompt_answer = 'T24 teach me' where id = auth.uid()
$sql$);
select public._probe('f_verified_at', $sql$
  update public.profiles set oau_verified_at = now() where id = auth.uid()
$sql$);
select public._probe('f_level', $sql$
  update public.profiles set level = 'Freshman' where id = auth.uid()
$sql$);
select public._probe('f_five', $sql$
  update public.profiles set music_skills = array['Sing', 'Rap', 'Produce', 'DJ', 'Guitar']::text[] where id = auth.uid()
$sql$);
select public._probe('f_unknown_skill', $sql$
  update public.profiles set music_skills = array['Sing', 'Kazoo']::text[] where id = auth.uid()
$sql$);
select public._probe('f_dup_skill', $sql$
  update public.profiles set music_skills = array['Sing', 'Sing']::text[] where id = auth.uid()
$sql$);
select public._probe('f_course_long', $sql$
  update public.profiles set course = repeat('x', 61) where id = auth.uid()
$sql$);
select public._probe('f_course_blank', $sql$
  update public.profiles set course = '   ' where id = auth.uid()
$sql$);
select public._probe('f_course_ctrl', $sql$
  update public.profiles set course = 'a' || chr(9) || 'b' where id = auth.uid()
$sql$);
select public._probe('f_prompt_unknown', $sql$
  update public.profiles set prompt_key = 'nope', prompt_answer = 'x' where id = auth.uid()
$sql$);
select public._probe('f_prompt_no_answer', $sql$
  update public.profiles set prompt_key = 'teach_me', prompt_answer = null where id = auth.uid()
$sql$);
select public._probe('f_answer_no_prompt', $sql$
  update public.profiles set prompt_key = null, prompt_answer = 'x' where id = auth.uid()
$sql$);
select public._probe('f_answer_long', $sql$
  update public.profiles set prompt_answer = repeat('x', 121) where id = auth.uid()
$sql$);
select public._probe('f_answer_blank', $sql$
  update public.profiles set prompt_answer = '   ' where id = auth.uid()
$sql$);
select public._probe('f_clear', $sql$
  update public.profiles set course = null, level = null, music_skills = '{}', prompt_key = null, prompt_answer = null where id = auth.uid()
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('req_nokey', $sql$
  select * from public.request_oau_code('wrong-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe('req_nullkey', $sql$
  select * from public.request_oau_code(null, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe('req_emptykey', $sql$
  select * from public.request_oau_code('', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe('req_bad_email_hash', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'short', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe('req_bad_code_hash', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', 'short', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe('req_plain_hint', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 'plain@student.oauife.edu.ng')
$sql$);
select public._probe('req_other_domain', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@gmail.com')
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00009-0000-0000-0000-000000000009","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('req_no_profile', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe('vf_no_profile', $sql$
  select * from public.verify_oau_code('1111111111111111111111111111111111111111111111111111111111111111')
$sql$);
select public._probe('st_no_profile', $sql$
  select * from public.my_oau_status()
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00008-0000-0000-0000-000000000008","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('req_suspended', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@student.oauife.edu.ng')
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('req_anon', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe('vf_anon', $sql$
  select * from public.verify_oau_code('1111111111111111111111111111111111111111111111111111111111111111')
$sql$);
select public._probe('st_anon', $sql$
  select * from public.my_oau_status()
$sql$);
select public._probe('ar_anon', $sql$
  select public.artist_oau_verified('24a0000a-0000-0000-0000-00000000000a')
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('vf_no_pending', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff') s
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('req_ok', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe_value('st_pending', $sql$
  select concat_ws('|', s.verified::text, s.pending::text, s.email_hint, s.attempts_left::text) from public.my_oau_status() s
$sql$);
select public._probe('req_cooldown', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '2222222222222222222222222222222222222222222222222222222222222222', 't•••@student.oauife.edu.ng')
$sql$);
reset role;
update private.oau_pending set sent_at = now() - interval '61 seconds' where user_id = '24a00005-0000-0000-0000-000000000005';
set local request.jwt.claims =
  '{"sub":"24a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('req_again', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '2222222222222222222222222222222222222222222222222222222222222222', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe_value('vf_old_code', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('1111111111111111111111111111111111111111111111111111111111111111') s
$sql$);
select public._probe_value('vf_good', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('2222222222222222222222222222222222222222222222222222222222222222') s
$sql$);
reset role;
insert into public._fixture (k, v)
select 'v1_verified', coalesce((select (oau_verified_at is not null)::text from public.profiles where id = '24a00005-0000-0000-0000-000000000005')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'v1_hash_row', coalesce((select count(*) from private.oau_verified_emails where email_hash = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' and user_id = '24a00005-0000-0000-0000-000000000005')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'v1_pending_gone', coalesce((select count(*) from private.oau_pending where user_id = '24a00005-0000-0000-0000-000000000005')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"24a00005-0000-0000-0000-000000000005","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('st_verified', $sql$
  select concat_ws('|', s.verified::text, s.pending::text) from public.my_oau_status() s
$sql$);
select public._probe('req_when_verified', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc', '3333333333333333333333333333333333333333333333333333333333333333', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe_value('vf_when_verified', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('3333333333333333333333333333333333333333333333333333333333333333') s
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('v2_req', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1111111111111111111111111111111111111111111111111111111111111111', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe_value('w1', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff') s
$sql$);
select public._probe_value('w2', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff') s
$sql$);
select public._probe_value('w3', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff') s
$sql$);
select public._probe_value('w4', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff') s
$sql$);
select public._probe_value('w5', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff') s
$sql$);
select public._probe_value('w_right_after_lock', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('1111111111111111111111111111111111111111111111111111111111111111') s
$sql$);
reset role;
update private.oau_pending set sent_at = now() - interval '61 seconds' where user_id = '24a00006-0000-0000-0000-000000000006';
reset role;
insert into public._fixture (k, v)
select 'v2_attempts_locked', coalesce((select attempts from private.oau_pending where user_id = '24a00006-0000-0000-0000-000000000006')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"24a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('v2_req_again', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '4444444444444444444444444444444444444444444444444444444444444444', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe_value('v2_taken', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('4444444444444444444444444444444444444444444444444444444444444444') s
$sql$);
reset role;
insert into public._fixture (k, v)
select 'v2_not_verified', coalesce((select (oau_verified_at is null)::text from public.profiles where id = '24a00006-0000-0000-0000-000000000006')::text, '<null>');
reset role;
insert into public._fixture (k, v)
select 'v2_pending_gone', coalesce((select count(*) from private.oau_pending where user_id = '24a00006-0000-0000-0000-000000000006')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"24a00006-0000-0000-0000-000000000006","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('v2_status', $sql$
  select concat_ws('|', s.verified::text, s.pending::text) from public.my_oau_status() s
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('v3_req', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc', '5555555555555555555555555555555555555555555555555555555555555555', 't•••@student.oauife.edu.ng')
$sql$);
reset role;
update private.oau_pending set expires_at = now() - interval '1 second' where user_id = '24a00007-0000-0000-0000-000000000007';
set local request.jwt.claims =
  '{"sub":"24a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('v3_status_expired', $sql$
  select concat_ws('|', s.verified::text, s.pending::text, s.email_hint, s.attempts_left::text) from public.my_oau_status() s
$sql$);
select public._probe_value('v3_expired', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('5555555555555555555555555555555555555555555555555555555555555555') s
$sql$);
select public._probe_value('v3_after_expired', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('5555555555555555555555555555555555555555555555555555555555555555') s
$sql$);
reset role;
update public.profiles set suspended_at = now() where id = '24a00005-0000-0000-0000-000000000005';
set local request.jwt.claims =
  '{"sub":"24a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('v3_req_suspended_owner', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '6666666666666666666666666666666666666666666666666666666666666666', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe_value('v3_taken_suspended_owner', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('6666666666666666666666666666666666666666666666666666666666666666') s
$sql$);
reset role;
delete from auth.users where id = '24a00005-0000-0000-0000-000000000005';
reset role;
insert into public._fixture (k, v)
select 'v1_rows_after_delete', coalesce((select (select count(*) from private.oau_verified_emails where email_hash = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa') || '|' || (select count(*) from private.oau_pending where user_id = '24a00005-0000-0000-0000-000000000005'))::text, '<null>');
set local request.jwt.claims =
  '{"sub":"24a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('v3_req_freed', $sql$
  select * from public.request_oau_code('t24-not-a-real-key', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '7777777777777777777777777777777777777777777777777777777777777777', 't•••@student.oauife.edu.ng')
$sql$);
select public._probe_value('v3_verified', $sql$
  select s.status || '|' || s.attempts_left::text from public.verify_oau_code('7777777777777777777777777777777777777777777777777777777777777777') s
$sql$);
reset role;
insert into public._fixture (k, v)
select 'v3_owns_hash', coalesce((select count(*) from private.oau_verified_emails where email_hash = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' and user_id = '24a00007-0000-0000-0000-000000000007')::text, '<null>');
reset role;
select public._probe('pending_attempts_range', $sql$
  insert into private.oau_pending (user_id, email_hash, code_hash, email_hint, expires_at, attempts) values ('24a00006-0000-0000-0000-000000000006', '1111111111111111111111111111111111111111111111111111111111111111', '2222222222222222222222222222222222222222222222222222222222222222', 't•••@student.oauife.edu.ng', now() + interval '1 minute', 6)
$sql$);
select public._probe('pending_bad_hint', $sql$
  insert into private.oau_pending (user_id, email_hash, code_hash, email_hint, expires_at) values ('24a00006-0000-0000-0000-000000000006', '1111111111111111111111111111111111111111111111111111111111111111', '2222222222222222222222222222222222222222222222222222222222222222', 'x@y.com', now() + interval '1 minute')
$sql$);
select public._probe('verified_bad_hash', $sql$
  insert into private.oau_verified_emails (email_hash, user_id) values ('short', '24a00006-0000-0000-0000-000000000006')
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('rl1', $sql$
  select public.check_rate_limit('oau_code', 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', 5, 3600)::text
$sql$);
select public._probe_value('rl2', $sql$
  select public.check_rate_limit('oau_code', 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', 5, 3600)::text
$sql$);
select public._probe_value('rl3', $sql$
  select public.check_rate_limit('oau_code', 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', 5, 3600)::text
$sql$);
select public._probe_value('rl4', $sql$
  select public.check_rate_limit('oau_code', 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', 5, 3600)::text
$sql$);
select public._probe_value('rl5', $sql$
  select public.check_rate_limit('oau_code', 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', 5, 3600)::text
$sql$);
select public._probe_value('rl6', $sql$
  select public.check_rate_limit('oau_code', 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', 5, 3600)::text
$sql$);
select public._probe_value('re1', $sql$
  select public.check_rate_limit('oau_email', '8888888888888888888888888888888888888888888888888888888888888888', 3, 3600)::text
$sql$);
select public._probe_value('re2', $sql$
  select public.check_rate_limit('oau_email', '8888888888888888888888888888888888888888888888888888888888888888', 3, 3600)::text
$sql$);
select public._probe_value('re3', $sql$
  select public.check_rate_limit('oau_email', '8888888888888888888888888888888888888888888888888888888888888888', 3, 3600)::text
$sql$);
select public._probe_value('re4', $sql$
  select public.check_rate_limit('oau_email', '8888888888888888888888888888888888888888888888888888888888888888', 3, 3600)::text
$sql$);
select public._probe_value('re_other_key', $sql$
  select public.check_rate_limit('oau_email', '7777777777777777777777777777777777777777777777777777777777777777', 3, 3600)::text
$sql$);
select public._probe_value('re_independent', $sql$
  select public.check_rate_limit('oau_code', '8888888888888888888888888888888888888888888888888888888888888888', 3, 3600)::text
$sql$);
select public._probe('rl_bogus', $sql$
  select public.check_rate_limit('bogus', 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', 5, 3600)
$sql$);
select public._probe_value('rl_song', $sql$
  select public.check_rate_limit('song_search', 'dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd', 5, 3600)::text
$sql$);
select public._probe_value('rl_ip', $sql$
  select public.check_rate_limit('ip', 'dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd', 5, 3600)::text
$sql$);
reset role;
select public._probe('rl_table_ok', $sql$
  insert into public.signup_attempts (bucket, key_hash, window_start, attempts) values ('oau_code', '9999999999999999999999999999999999999999999999999999999999999999', now() - interval '40 days', 1)
$sql$);
select public._probe('rl_table_email', $sql$
  insert into public.signup_attempts (bucket, key_hash, window_start, attempts) values ('oau_email', '6666666666666666666666666666666666666666666666666666666666666666', now() - interval '40 days', 1)
$sql$);
select public._probe('rl_table_bad', $sql$
  insert into public.signup_attempts (bucket, key_hash, window_start, attempts) values ('oau_codes', '9999999999999999999999999999999999999999999999999999999999999999', now() - interval '40 days', 1)
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('m_c1', $sql$
  select concat_ws('|', m.verified::text, m.course, m.level, m.music_skills::text, m.prompt_key, m.prompt_answer) from public.my_matches() m where m.display_name = 'T24 Verified Cand'
$sql$);
select public._probe_value('m_c2', $sql$
  select concat_ws('|', m.verified::text, m.course, m.level, m.music_skills::text, m.prompt_key, m.prompt_answer) from public.my_matches() m where m.display_name = 'T24 Plain Cand'
$sql$);
select public._probe_count('m_c3', $sql$
  select 1 from public.my_matches() m where m.display_name = 'T24 Verified NoMusic'
$sql$);
select public._probe_value('m_rank', $sql$
  select (a.rank < b.rank)::text from public.my_matches() a, public.my_matches() b where a.display_name = 'T24 Verified Cand' and b.display_name = 'T24 Plain Cand'
$sql$);
reset role;
insert into public._fixture (k, v) select 'off_c1', mo.id::text from public.match_offers mo where mo.viewer_id = '24a00001-0000-0000-0000-000000000001' and mo.candidate_id = '24a00002-0000-0000-0000-000000000002';
reset role;
insert into public._fixture (k, v)
select 'score_gap', coalesce((select (select score from public.match_offers where viewer_id = '24a00001-0000-0000-0000-000000000001' and candidate_id = '24a00002-0000-0000-0000-000000000002') - (select score from public.match_offers where viewer_id = '24a00001-0000-0000-0000-000000000001' and candidate_id = '24a00003-0000-0000-0000-000000000003'))::text, '<null>');
set local request.jwt.claims =
  '{"sub":"24a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('d_c1', $sql$
  select concat_ws('|', d.verified::text, d.course, d.level, d.music_skills::text, d.prompt_key, d.prompt_answer) from public.match_detail((select v::uuid from public._fixture where k = 'off_c1')) d
$sql$);
reset role;
insert into public.match_decisions (viewer_id, candidate_id, decision) values ('24a00001-0000-0000-0000-000000000001', '24a00002-0000-0000-0000-000000000002', 'hi'), ('24a00002-0000-0000-0000-000000000002', '24a00001-0000-0000-0000-000000000001', 'hi');
set local request.jwt.claims =
  '{"sub":"24a00001-0000-0000-0000-000000000001","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('c_c1', $sql$
  select concat_ws('|', c.verified::text, c.course, c.level, c.music_skills::text, c.prompt_key, c.prompt_answer) from public.my_connections() c where c.display_name = 'T24 Verified Cand'
$sql$);
select public._probe_value('ar_verified', $sql$
  select public.artist_oau_verified('24a0000a-0000-0000-0000-00000000000a')::text
$sql$);
select public._probe_value('ar_plain', $sql$
  select public.artist_oau_verified('24a0000c-0000-0000-0000-00000000000c')::text
$sql$);
select public._probe_value('ar_suspended', $sql$
  select public.artist_oau_verified('24a0000b-0000-0000-0000-00000000000b')::text
$sql$);
select public._probe_value('ar_unknown', $sql$
  select public.artist_oau_verified('24e00000-0000-0000-0000-00000000ffff')::text
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00009-0000-0000-0000-000000000009","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ar_no_profile', $sql$
  select public.artist_oau_verified('24a0000a-0000-0000-0000-00000000000a')
$sql$);
set local request.jwt.claims =
  '{"sub":"24a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
insert into public._fixture (k, v) select 'v3_export', public.export_my_data()::text;

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_ok'),
  'ok',
  'a member can edit course, level, skills and the prompt with their own session'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_verified_at'),
  '42501',
  'and cannot write oau_verified_at'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_level'),
  '23514',
  'a level outside the list is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_five'),
  '23514',
  'five skills are refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_unknown_skill'),
  '23514',
  'an unknown skill is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_dup_skill'),
  '23514',
  'a repeated skill is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_course_long'),
  '23514',
  'a course of 61 characters is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_course_blank'),
  '23514',
  'a blank course is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_course_ctrl'),
  '23514',
  'a course with a control character is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_prompt_unknown'),
  '23514',
  'an unknown prompt is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_prompt_no_answer'),
  '23514',
  'a prompt with no answer is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_answer_no_prompt'),
  '23514',
  'an answer with no prompt is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_answer_long'),
  '23514',
  'an answer of 121 characters is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_answer_blank'),
  '23514',
  'a blank answer is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'f_clear'),
  'ok',
  'everything can be cleared back to nothing'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_nokey'),
  'P0073',
  'a wrong key is refused: server_key_invalid'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_nullkey'),
  'P0073',
  'a null key is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_emptykey'),
  'P0073',
  'an empty key is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_bad_email_hash'),
  '22023',
  'a malformed email hash is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_bad_code_hash'),
  '22023',
  'a malformed code hash is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_plain_hint'),
  '22023',
  'an unmasked address is refused as the hint'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_other_domain'),
  '22023',
  'a mask for another domain is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_no_profile'),
  'P0031',
  'signed in with no profile: not_a_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'vf_no_profile'),
  'P0031',
  'verify: not_a_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'st_no_profile'),
  'P0031',
  'status: not_a_member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_suspended'),
  'P0031',
  'a suspended member cannot ask for a code'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_anon'),
  '42501',
  'signed out: no execute privilege on request_oau_code()'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'vf_anon'),
  '42501',
  'signed out: none on verify_oau_code()'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'st_anon'),
  '42501',
  'signed out: none on my_oau_status()'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_anon'),
  '42501',
  'signed out: none on artist_oau_verified()'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'vf_no_pending'),
  'no_pending|0',
  'a member cannot verify without a code the server issued: there is nothing pending'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_ok'),
  'ok',
  'with the key, a member can be sent a code'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'st_pending'),
  'false|true|t•••@student.oauife.edu.ng|5',
  'the status shows pending, the MASKED address and five attempts'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_cooldown'),
  'P0075',
  'a second code inside 60 seconds is refused: oau_cooldown'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_again'),
  'ok',
  'after 60 seconds a new code is allowed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'vf_old_code'),
  'wrong|4',
  'and the old code no longer works'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'vf_good'),
  'verified|0',
  'the new code verifies'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'v1_verified'),
  'true',
  'the profile is marked verified'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'v1_hash_row'),
  '1',
  'the email HASH is recorded against the account'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'v1_pending_gone'),
  '0',
  'and the pending row is gone'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'st_verified'),
  'true|false',
  'the status says verified and nothing pending'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'req_when_verified'),
  'P0074',
  'a verified member cannot ask for another code: already_verified'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'vf_when_verified'),
  'already_verified|0',
  'and verify says so'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v2_req'),
  'ok',
  'a second account can be sent a code for an email another account already verified (nothing is said)'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w1'),
  'wrong|4',
  'first wrong code: four left'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w2'),
  'wrong|3',
  'second: three left'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w3'),
  'wrong|2',
  'third: two left'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w4'),
  'wrong|1',
  'fourth: one left'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w5'),
  'locked|0',
  'fifth: locked'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w_right_after_lock'),
  'locked|0',
  'and the right code is refused once locked'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'v2_attempts_locked'),
  '5',
  'the count was committed, not rolled back'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v2_req_again'),
  'ok',
  'a fresh code can be asked for after the cooldown'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v2_taken'),
  'taken|0',
  'the right code for an email that already verified another account is ''taken'''
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'v2_not_verified'),
  'true',
  'and the second account is not verified'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'v2_pending_gone'),
  '0',
  'with its pending row removed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v2_status'),
  'false|false',
  'the status says neither verified nor pending'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v3_req'),
  'ok',
  'a third member can ask for a code'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v3_status_expired'),
  'false|false',
  'an expired code reads as not pending'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v3_expired'),
  'expired|0',
  'and verifying it says expired'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v3_after_expired'),
  'no_pending|0',
  'which removes it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v3_req_suspended_owner'),
  'ok',
  'an email whose owner is SUSPENDED can still be asked for'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v3_taken_suspended_owner'),
  'taken|0',
  'but it stays taken: suspension does not free it'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'v1_rows_after_delete'),
  '0|0',
  'deleting the owner''s account removes the email''s row and any pending one'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v3_req_freed'),
  'ok',
  'so the email can be asked for again'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'v3_verified'),
  'verified|0',
  'and verifies a different account'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'v3_owns_hash'),
  '1',
  'which now owns the hash'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', (select string_agg(column_name::text, ',' order by ordinal_position) from information_schema.columns where table_schema = 'private' and table_name = 'oau_pending'), (select string_agg(column_name::text, ',' order by ordinal_position) from information_schema.columns where table_schema = 'private' and table_name = 'oau_verified_emails'))))::text,
  'user_id,email_hash,code_hash,email_hint,sent_at,expires_at,attempts|email_hash,user_id,verified_at',
  'neither table has a column that could hold an email address'
);

insert into _tap (line)
select is(
  ((select concat_ws(',', has_table_privilege('anon', 'private.oau_pending', 'select,insert,update,delete,truncate,references,trigger')::text, has_table_privilege('authenticated', 'private.oau_pending', 'select,insert,update,delete,truncate,references,trigger')::text, has_table_privilege('anon', 'private.oau_verified_emails', 'select,insert,update,delete,truncate,references,trigger')::text, has_table_privilege('authenticated', 'private.oau_verified_emails', 'select,insert,update,delete,truncate,references,trigger')::text, (select relrowsecurity::text from pg_class where oid = 'private.oau_pending'::regclass), (select relrowsecurity::text from pg_class where oid = 'private.oau_verified_emails'::regclass))))::text,
  'false,false,false,false,true,true',
  'no client privilege on either table, and RLS is on'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'pending_attempts_range'),
  '23514',
  'the attempt counter cannot pass five'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'pending_bad_hint'),
  '23514',
  'the stored mask must be a mask'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'verified_bad_hash'),
  '23514',
  'the stored email hash must be 64 hex characters'
);

insert into _tap (line)
select is(
  ((select concat_ws(',', has_function_privilege('anon', 'public.request_oau_code(text, text, text, text)', 'execute')::text, has_function_privilege('authenticated', 'public.request_oau_code(text, text, text, text)', 'execute')::text, has_function_privilege('anon', 'public.verify_oau_code(text)', 'execute')::text, has_function_privilege('authenticated', 'public.verify_oau_code(text)', 'execute')::text, has_function_privilege('anon', 'public.my_oau_status()', 'execute')::text, has_function_privilege('authenticated', 'public.my_oau_status()', 'execute')::text, has_function_privilege('anon', 'public.artist_oau_verified(uuid)', 'execute')::text, has_function_privilege('authenticated', 'public.artist_oau_verified(uuid)', 'execute')::text, has_function_privilege('authenticated', 'private.assert_server_key(text)', 'execute')::text)))::text,
  'false,true,false,true,false,true,false,true,false',
  'the four public functions are granted to authenticated and never to anon; the key check to nobody'
);

insert into _tap (line)
select is(
  ((select concat_ws(',', has_column_privilege('authenticated', 'public.profiles', 'oau_verified_at', 'update')::text, has_column_privilege('authenticated', 'public.profiles', 'course', 'update')::text, has_column_privilege('authenticated', 'public.profiles', 'level', 'update')::text, has_column_privilege('authenticated', 'public.profiles', 'music_skills', 'update')::text, has_column_privilege('authenticated', 'public.profiles', 'prompt_key', 'update')::text, has_column_privilege('authenticated', 'public.profiles', 'prompt_answer', 'update')::text)))::text,
  'false,true,true,true,true,true',
  'the five fields are editable and oau_verified_at is not'
);

insert into _tap (line)
select is(
  ((select count(*) from public.profiles where music_skills is null))::text,
  '0',
  'every existing member got an empty skills list, not null'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rl1'),
  'true',
  'the oau_code bucket counts: the first request is allowed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rl5'),
  'true',
  'the fifth is allowed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rl6'),
  'false',
  'the sixth is over the limit'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 're1'),
  'true',
  'the oau_email bucket counts per student email hash: the first code for an address is allowed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 're3'),
  'true',
  'the third is allowed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 're4'),
  'false',
  'the fourth in the hour is refused, so one inbox cannot be flooded'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 're_other_key'),
  'true',
  'another address has its own allowance'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 're_independent'),
  'true',
  'and the same digest in the member bucket is counted separately'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rl_bogus'),
  '22023',
  'the guard is still closed: an unknown bucket is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rl_song'),
  'true',
  'song_search (0033) still works'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rl_ip'),
  'true',
  'and so does an older bucket'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rl_table_ok'),
  'ok',
  'the table CHECK accepts oau_code'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rl_table_email'),
  'ok',
  'the table CHECK accepts oau_email too'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rl_table_bad'),
  '23514',
  'and still refuses a bucket that is not on the list'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', (select count(*) from unnest(array['ip','email','join_ip','join_email','join_miss','song_search','oau_code','oau_email']) n where (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.signup_attempts'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%bucket%') like '%''' || n || '''%'), (select count(*) from pg_constraint where conrelid = 'public.signup_attempts'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%bucket%'), (select conname from pg_constraint where conrelid = 'public.signup_attempts'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%bucket%'))))::text,
  '8|1|signup_attempts_bucket_known',
  'the CHECK lists all eight buckets, is the only one that mentions the bucket, and kept its name'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_c1'),
  'true|T24 Course|300L|{Produce,Keys}|party_song|T24 answer',
  'the verified candidate''s card carries verified and every About-you field'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_c2'),
  'false|{}',
  'an unverified candidate with nothing filled in reads false and empty'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_c3'),
  '0',
  'a verified candidate with no shared music is NOT in the stack: the bonus cannot admit anybody'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'm_rank'),
  'true',
  'the verified candidate ranks above an otherwise identical one'
);

insert into _tap (line)
select is(
  (select v from public._fixture where k = 'score_gap'),
  '2',
  'by exactly two points'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'd_c1'),
  'true|T24 Course|300L|{Produce,Keys}|party_song|T24 answer',
  'match_detail returns the same six columns'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c_c1'),
  'true|T24 Course|300L|{Produce,Keys}|party_song|T24 answer',
  'and so does my_connections'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', pg_get_function_result('public.my_matches()'::regprocedure), pg_get_function_result('public.match_detail(uuid)'::regprocedure), pg_get_function_result('public.my_connections()'::regprocedure))))::text,
  'TABLE(offer_id uuid, rank integer, display_name text, photo_path text, reason text, genres text[], intents text[], verified boolean, course text, level text, music_skills text[], prompt_key text, prompt_answer text)|TABLE(photo_paths text[], shared_artists jsonb, shared_songs jsonb, shared_genres text[], verified boolean, course text, level text, music_skills text[], prompt_key text, prompt_answer text)|TABLE(connection_id uuid, display_name text, photo_path text, whatsapp text, instagram text, connected_at timestamp with time zone, verified boolean, course text, level text, music_skills text[], prompt_key text, prompt_answer text)',
  'the three return types are exactly the ones promised'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_verified'),
  'true',
  'a verified artist reads true'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_plain'),
  'false',
  'an unverified artist reads false'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_suspended'),
  'false',
  'a suspended artist reads false, the same as not verified'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_unknown'),
  'false',
  'an unknown artist reads false'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ar_no_profile'),
  'P0031',
  'a non-member is refused'
);

insert into _tap (line)
select is(
  ((select string_agg(k, ',' order by k collate "C") from jsonb_object_keys(public._xj('v3_export')) k))::text,
  'about,ambient_taps,app_events,artist,artist_applications,blocks,connections,decisions,exported_at,follows,photos,pinned_songs,plays,profile,reports,saves,taste',
  'the export keeps exactly the same top-level sections'
);

insert into _tap (line)
select is(
  ((select string_agg(k, ',' order by k collate "C") from jsonb_object_keys(public._xj('v3_export') -> 'profile') k))::text,
  'age_confirmed_at,course,display_name,display_name_chosen,email,instagram,is_admin,is_artist,is_manager,joined_at,level,music_skills,oau_verified_at,prompt_answer,prompt_key,terms_accepted_at,terms_version,whatsapp',
  'the profile section gained the five fields and oau_verified_at'
);

insert into _tap (line)
select is(
  ((select concat_ws('|', ((public._xj('v3_export') #>> '{profile,oau_verified_at}') is not null)::text, public._xj('v3_export') #>> '{profile,course}')))::text,
  'true|T24 V3 Course',
  'and holds their own values'
);

insert into _tap (line)
select is(
  ((select (public._xj('v3_export')::text !~ '([0-9a-f]{64}|student\.oauife|•••)')))::text,
  'true',
  'the export holds no hash, no student address and no mask'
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
