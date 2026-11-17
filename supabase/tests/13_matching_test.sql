-- pgTAP: M4 matching (0027).
--
-- RUN THIS AFTER 0027. Against a database without it, every assertion fails
-- with 42883 (no such function).
--
-- Paste this between "begin;" and nothing else — there is no rollback line:
--
--   begin;
--   <paste this whole file>
--
-- The last statement raises an exception, which aborts the transaction and
-- discards everything: the fixture users and profiles, their photos, follows
-- and pinned songs, the referral links the 0016 triggers create for them, the
-- offers my_matches() builds, the decisions, the probe tables and the temp
-- table. Nothing is kept. That RAISE is also how the results reach you: the
-- Supabase SQL Editor shows only the last statement's result, so every
-- assertion appends a line to a temp table and the exception message carries
-- the whole transcript.
--
-- Any line starting "not ok" is a failure, and the line after it says which.
--
-- MUST run inside a transaction. This file writes auth.users, public.profiles,
-- public.artists, public.profile_photos, public.artist_follows and
-- public.pinned_songs, and it calls my_matches() and decide_match(), which
-- write public.match_offers and public.match_decisions. Run it without the
-- leading `begin;` and all of that commits. It also uses SET LOCAL ROLE, which
-- outside a transaction is silently lost, so every assertion would pass for
-- the wrong reason.
--
-- ---------------------------------------------------------------------------
-- TWO TRAPS THIS FILE IS WRITTEN AROUND
--
-- 1. match_offers and match_decisions have NO client grants at all. A probe
--    running as `authenticated` that tried to read an offer id directly would
--    record 42501 from the select instead of the answer the case is about —
--    docs/SECURITY.md lesson 3. Every offer id this file needs is read into
--    public._fixture as the OWNER, after `reset role`, and the probes read it
--    from there.
--
-- 2. profile_photos also has no client grants (0022), so the fixture photos
--    are inserted as the owner for the same reason. Their `path` column is
--    GENERATED, so the ids are given explicitly and the expected paths are
--    built from user_id and photo id rather than read back.
--
-- ---------------------------------------------------------------------------
-- What this file does NOT test, and why
--
-- The 24-hour expiry itself. Everything here runs inside one transaction, so
-- now() does not move and the cache can never go stale. Asserting the rebuild
-- would mean back-dating computed_at by hand, which tests an UPDATE this file
-- performed rather than the function's own clock. What IS covered is the other
-- half: that a second call inside the window returns the SAME offer ids rather
-- than rebuilding.
--
-- The advisory lock's serialisation. A single session cannot block against
-- itself, the same reason test 12 cannot cover two managers racing.
--
-- The storage read policy. can_view_photo() is asserted directly, which is
-- what the policy calls; a storage.objects fixture would add nothing and
-- cannot be cleaned up anyway (protect_delete, docs/SECURITY.md lesson 8).
-- ---------------------------------------------------------------------------

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(41);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   V   T13 Viewer      the caller for most cases. Photo 'everyone', follows
--                       A1, pins song 1, genres {Afrobeats, Gospel},
--                       intents {friends, meet_someone}, both handles set
--   C1  T13 Cand One    follows A1, genres {Afrobeats},
--                       intents {friends, meet_someone}. TWO photos: slot 1
--                       'everyone', slot 2 'matches'.
--                       The only candidate carrying all four signal types:
--                       artist 3 + genre 1 + intent 1 = SCORE 5 -> rank 1
--   C2  T13 Cand Two    pins song 1, genres {Hip-hop}, no intents.
--                       song 4 = SCORE 4 -> rank 2
--   C3  T13 Cand Three  genres {Afrobeats, Gospel}, intents {network}.
--                       two genres = SCORE 2 -> rank 3
--
--   Scores use the weights in 0027: song 4, artist 3, genre 1, and a flat 1
--   however many intents align. C2 above C3 is the whole point of the
--   stack_rank2_name assertion -- under flat weighting C2 scored 1 and C3
--   scored 2, and the order was the other way round.
--
--   Assertions that count rows from my_matches() filter to T13 % to stay
--   robust against other profiles in the dev database. So do the two that
--   check the fixtures' ORDER: my_matches() returns every qualifying member of
--   the whole database, so a real profile sharing a genre with V sits between
--   the fixtures and shifts every absolute rank. They use row_number() over
--   the filtered set instead, and the offer ids this file decides on are
--   fetched by candidate id rather than by rank, so a real profile at rank 1
--   can never be the one a decision lands on.
--   C4  T13 Cand Four   NOTHING musical in common, intents {friends}.
--                       EXCLUDED: intent overlap alone never qualifies
--   C5  T13 Cand Five   follows A1 but has NO photo. EXCLUDED
--   C6  T13 Cand Six    follows A1, photo is 'matches' only. EXCLUDED
--   C7  T13 Cand Seven  follows A1, display_name_set false. EXCLUDED
--   NP  T13 No Photo    a member with no photo: the P0046 refusal
--   A1  T13 Act One     the followed artist. Deliberately has no photo, so it
--                       is never itself a candidate
--
--   NM  signed in, NO profile — the P0031 refusal
-- ---------------------------------------------------------------------------

-- referral_links.owner_id is ON DELETE SET NULL, not cascade, so the links the
-- 0016 triggers make for these fixtures would outlive the users. Deleted first
-- and by owner, which is the only thing that can.
delete from public.referral_links
 where owner_id in (
   '13a11111-0000-0000-0000-000000000001',
   '13a22222-0000-0000-0000-000000000002',
   '13a33333-0000-0000-0000-000000000003',
   '13a44444-0000-0000-0000-000000000004',
   '13a55555-0000-0000-0000-000000000005',
   '13a66666-0000-0000-0000-000000000006',
   '13a77777-0000-0000-0000-000000000007',
   '13a88888-0000-0000-0000-000000000008',
   '13a99999-0000-0000-0000-000000000009',
   '13aaaaaa-0000-0000-0000-00000000000a'
 );

delete from public.artists
 where id = '13aaaaaa-0000-0000-0000-00000000000a';

-- profiles cascade from auth.users (0001); profile_photos, artist_follows,
-- pinned_songs, match_offers and match_decisions all cascade from profiles,
-- so deleting the users clears everything else this file writes.
delete from auth.users
 where id in (
   '13a11111-0000-0000-0000-000000000001',
   '13a22222-0000-0000-0000-000000000002',
   '13a33333-0000-0000-0000-000000000003',
   '13a44444-0000-0000-0000-000000000004',
   '13a55555-0000-0000-0000-000000000005',
   '13a66666-0000-0000-0000-000000000006',
   '13a77777-0000-0000-0000-000000000007',
   '13a88888-0000-0000-0000-000000000008',
   '13a99999-0000-0000-0000-000000000009',
   '13aaaaaa-0000-0000-0000-00000000000a',
   '13b11111-0000-0000-0000-000000000011'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000',
   '13a11111-0000-0000-0000-000000000001',
   'authenticated', 'authenticated', 't13.viewer@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13a22222-0000-0000-0000-000000000002',
   'authenticated', 'authenticated', 't13.one@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13a33333-0000-0000-0000-000000000003',
   'authenticated', 'authenticated', 't13.two@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13a44444-0000-0000-0000-000000000004',
   'authenticated', 'authenticated', 't13.three@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13a55555-0000-0000-0000-000000000005',
   'authenticated', 'authenticated', 't13.four@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13a66666-0000-0000-0000-000000000006',
   'authenticated', 'authenticated', 't13.five@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13a77777-0000-0000-0000-000000000007',
   'authenticated', 'authenticated', 't13.six@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13a88888-0000-0000-0000-000000000008',
   'authenticated', 'authenticated', 't13.seven@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13a99999-0000-0000-0000-000000000009',
   'authenticated', 'authenticated', 't13.nophoto@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13aaaaaa-0000-0000-0000-00000000000a',
   'authenticated', 'authenticated', 't13.act@example.edu', '',
   now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000',
   '13b11111-0000-0000-0000-000000000011',
   'authenticated', 'authenticated', 't13.nomember@example.edu', '',
   now(), now(), now());

-- display_name_set defaults to FALSE (0007), so every candidate that is meant
-- to be eligible sets it explicitly. C7 deliberately leaves it false: a name
-- derived from an email must never be shown, so that row must not appear in
-- anybody's stack.
insert into public.profiles
  (id, display_name, display_name_set, genres, intents, whatsapp, instagram)
values
  ('13a11111-0000-0000-0000-000000000001', 'T13 Viewer', true,
   array['Afrobeats', 'Gospel']::text[],
   array['friends', 'meet_someone']::text[],
   '+2348098765432', 't13_viewer'),
  ('13a22222-0000-0000-0000-000000000002', 'T13 Cand One', true,
   array['Afrobeats']::text[],
   array['friends', 'meet_someone']::text[],
   '+2348012345678', 't13_cand_one'),
  ('13a33333-0000-0000-0000-000000000003', 'T13 Cand Two', true,
   array['Hip-hop']::text[], '{}'::text[], null, null),
  ('13a44444-0000-0000-0000-000000000004', 'T13 Cand Three', true,
   array['Afrobeats', 'Gospel']::text[],
   array['network']::text[], null, null),
  ('13a55555-0000-0000-0000-000000000005', 'T13 Cand Four', true,
   array['Amapiano']::text[], array['friends']::text[], null, null),
  ('13a66666-0000-0000-0000-000000000006', 'T13 Cand Five', true,
   '{}'::text[], '{}'::text[], null, null),
  ('13a77777-0000-0000-0000-000000000007', 'T13 Cand Six', true,
   '{}'::text[], '{}'::text[], null, null),
  ('13a88888-0000-0000-0000-000000000008', 'T13 Cand Seven', false,
   '{}'::text[], '{}'::text[], null, null),
  ('13a99999-0000-0000-0000-000000000009', 'T13 No Photo', true,
   array['Afrobeats']::text[], '{}'::text[], null, null),
  ('13aaaaaa-0000-0000-0000-00000000000a', 'T13 Act Owner', true,
   '{}'::text[], '{}'::text[], null, null);

insert into public.artists (id, artist_name)
values ('13aaaaaa-0000-0000-0000-00000000000a', 'T13 Act One');

-- Everyone who shares the artist with V. C5, C6 and C7 are here so that their
-- exclusion is provably about the photo and the name, not about the score.
insert into public.artist_follows (user_id, artist_id)
values
  ('13a11111-0000-0000-0000-000000000001', '13aaaaaa-0000-0000-0000-00000000000a'),
  ('13a22222-0000-0000-0000-000000000002', '13aaaaaa-0000-0000-0000-00000000000a'),
  ('13a66666-0000-0000-0000-000000000006', '13aaaaaa-0000-0000-0000-00000000000a'),
  ('13a77777-0000-0000-0000-000000000007', '13aaaaaa-0000-0000-0000-00000000000a'),
  ('13a88888-0000-0000-0000-000000000008', '13aaaaaa-0000-0000-0000-00000000000a');

-- An itunes pin needs a numeric source_id (pinned_songs_source_consistent,
-- 0008). V and C2 pin the same one, which is the shared-song branch.
insert into public.pinned_songs
  (user_id, position, title, artist, source, source_id)
values
  ('13a11111-0000-0000-0000-000000000001', 1,
   'T13 Song One', 'T13 Singer', 'itunes', '1300000013'),
  ('13a33333-0000-0000-0000-000000000003', 1,
   'T13 Song One', 'T13 Singer', 'itunes', '1300000013');

-- profile_photos has NO client grants (0022), so this runs as the owner. The
-- ids are explicit because `path` is generated from user_id and id, and the
-- can_view_photo cases below need to name a path exactly.
insert into public.profile_photos (id, user_id, position, visibility)
values
  ('13f11111-0000-0000-0000-000000000001',
   '13a11111-0000-0000-0000-000000000001', 1, 'everyone'),
  ('13f22222-0000-0000-0000-000000000002',
   '13a22222-0000-0000-0000-000000000002', 1, 'everyone'),
  -- C1's second slot is 'matches': invisible on a card, visible once the pair
  -- has exchanged a mutual hi.
  ('13f22222-0000-0000-0000-000000000022',
   '13a22222-0000-0000-0000-000000000002', 2, 'matches'),
  ('13f33333-0000-0000-0000-000000000003',
   '13a33333-0000-0000-0000-000000000003', 1, 'everyone'),
  ('13f44444-0000-0000-0000-000000000004',
   '13a44444-0000-0000-0000-000000000004', 1, 'everyone'),
  ('13f55555-0000-0000-0000-000000000005',
   '13a55555-0000-0000-0000-000000000005', 1, 'everyone'),
  -- C6 has a photo, but not one a stranger can see.
  ('13f66666-0000-0000-0000-000000000006',
   '13a77777-0000-0000-0000-000000000007', 1, 'matches'),
  ('13f77777-0000-0000-0000-000000000007',
   '13a88888-0000-0000-0000-000000000008', 1, 'everyone');

-- ---------------------------------------------------------------------------
-- Probe harness, same shape as 04, 09, 11 and 12.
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
    -- ASSERT_FAILURE is excluded from OTHERS. Nothing in 0027 raises P0004,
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

-- Offer ids and other owner-only reads land here, because the probes cannot
-- select from match_offers themselves. See trap 1 in the header.
drop table if exists public._fixture;

create table public._fixture (k text primary key, v text not null);

grant select on public._fixture to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1. V builds the stack
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"13a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('stack_size', $sql$
  select 1 from public.my_matches() m where m.display_name like 'T13 %'
$sql$);

-- Rank is relative to the T13 fixtures, not absolute. my_matches() returns
-- every qualifying member of the whole database, and a real profile sharing a
-- genre with V sits between the fixtures and shifts every absolute rank.
-- row_number() over the filtered set asserts what this file actually controls:
-- the ORDER the fixtures come in.
select public._probe_value('stack_rank1_name', $sql$
  select t.display_name from (
    select m.display_name, row_number() over (order by m.rank) as t13_rank
      from public.my_matches() m
     where m.display_name like 'T13 %'
  ) t where t.t13_rank = 1
$sql$);

-- This one assertion is what locks the WEIGHTS in. C2 shares a single pinned
-- song (4) and C3 shares two genres (2), so C2 ranks higher. Under the flat
-- weighting these numbers replaced, C2 scored 1 and C3 scored 2 and this row
-- was C3 — so a regression to flat weights fails here and nowhere else.
select public._probe_value('stack_rank2_name', $sql$
  select t.display_name from (
    select m.display_name, row_number() over (order by m.rank) as t13_rank
      from public.my_matches() m
     where m.display_name like 'T13 %'
  ) t where t.t13_rank = 2
$sql$);

-- Named directly rather than by rank: this case is about the reason string,
-- and nothing is gained by reaching it through a position.
select public._probe_value('stack_rank1_reason', $sql$
  select m.reason from public.my_matches() m
   where m.display_name = 'T13 Cand One'
$sql$);

select public._probe_value('reason_song', $sql$
  select m.reason from public.my_matches() m
   where m.display_name = 'T13 Cand Two'
$sql$);

select public._probe_value('reason_genre', $sql$
  select m.reason from public.my_matches() m
   where m.display_name = 'T13 Cand Three'
$sql$);

-- Intent overlap alone must not qualify: C4 shares 'friends' with V and
-- nothing musical at all.
select public._probe_count('excl_intent_only', $sql$
  select 1 from public.my_matches() m
   where m.display_name = 'T13 Cand Four'
$sql$);

select public._probe_count('excl_no_photo', $sql$
  select 1 from public.my_matches() m
   where m.display_name = 'T13 Cand Five'
$sql$);

select public._probe_count('excl_matches_only_photo', $sql$
  select 1 from public.my_matches() m
   where m.display_name = 'T13 Cand Six'
$sql$);

select public._probe_count('excl_name_not_set', $sql$
  select 1 from public.my_matches() m
   where m.display_name = 'T13 Cand Seven'
$sql$);

-- The whole point of the offer id. A candidate's profile id is not a column
-- the function has, so asking for it is a 42703 rather than a null.
select public._probe('no_candidate_id', $sql$
  select m.candidate_id from public.my_matches() m limit 1
$sql$);

select public._probe_value('rank1_photo_path', $sql$
  select m.photo_path from public.my_matches() m
   where m.display_name = 'T13 Cand One'
$sql$);

-- V chose meet_someone, so C1's copy of it is shown.
select public._probe_value('intents_meet_someone_shown', $sql$
  select ('meet_someone' = any(m.intents))::text
    from public.my_matches() m
   where m.display_name = 'T13 Cand One'
$sql$);

-- 0037: the card carries six more columns. A candidate who is not verified and has
-- filled in nothing reads false and empty (concat_ws skips the nulls).
select public._probe_value('new_cols_unverified', $sql$
  select concat_ws('|', m.verified::text, m.department, m.level, m.music_skills::text, m.prompt_key, m.prompt_answer)
    from public.my_matches() m
   where m.display_name = 'T13 Cand One'
$sql$);

-- ---------------------------------------------------------------------------
-- The cache itself, read as the owner.
-- ---------------------------------------------------------------------------
reset role;

insert into public._fixture (k, v)
select 'offers_for_v', count(*)::text
  from public.match_offers mo
  join public.profiles p on p.id = mo.candidate_id
 where mo.viewer_id = '13a11111-0000-0000-0000-000000000001'
   and p.display_name like 'T13 %';

-- Fetched by CANDIDATE, never by rank. A real profile taking rank 1 would
-- otherwise hand this key a stranger's offer, and the cases below would then
-- say hi to a real member of the app and still report plausible answers --
-- a test passing for entirely the wrong reason.
insert into public._fixture (k, v)
select 'v_c1_offer', mo.id::text
  from public.match_offers mo
 where mo.viewer_id = '13a11111-0000-0000-0000-000000000001'
   and mo.candidate_id = '13a22222-0000-0000-0000-000000000002';

insert into public._fixture (k, v)
select 'v_c3_offer', mo.id::text
  from public.match_offers mo
 where mo.viewer_id = '13a11111-0000-0000-0000-000000000001'
   and mo.candidate_id = '13a44444-0000-0000-0000-000000000004';

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'offers_for_v'),
  '3',
  'the cache holds exactly the three qualifying candidates'
);

-- A second call inside the window must not rebuild: the rank-1 offer keeps its
-- id. This is the half of the 24-hour behaviour a single transaction can show.
set local role authenticated;

select public._probe_value('cache_stable', $sql$
  select (m.offer_id::text = (select f.v from public._fixture f
                               where f.k = 'v_c1_offer'))::text
    from public.my_matches() m
   where m.display_name = 'T13 Cand One'
$sql$);

-- ---------------------------------------------------------------------------
-- 2. The two refusals
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"13a99999-0000-0000-0000-000000000009","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('no_photo_refused', $sql$
  select 1 from public.my_matches()
$sql$);

set local request.jwt.claims =
  '{"sub":"13b11111-0000-0000-0000-000000000011","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe('non_member_refused', $sql$
  select 1 from public.my_matches()
$sql$);

-- ---------------------------------------------------------------------------
-- 3. Deciding: a pass, then the refusals a second decision gets
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"13a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('pass_not_mutual', format($sql$
  select d.mutual::text
    from public.decide_match(%L::uuid, 'pass') d
$sql$, (select f.v from public._fixture f where f.k = 'v_c3_offer')));

-- The stack shrinks immediately, and does not top up.
select public._probe_count('stack_after_pass', $sql$
  select 1 from public.my_matches() m where m.display_name like 'T13 %'
$sql$);

select public._probe_count('passed_person_gone', $sql$
  select 1 from public.my_matches() m
   where m.display_name = 'T13 Cand Three'
$sql$);

-- A pass is final.
select public._probe('pass_is_final', format($sql$
  select 1 from public.decide_match(%L::uuid, 'pass')
$sql$, (select f.v from public._fixture f where f.k = 'v_c3_offer')));

select public._probe('bad_decision_value', format($sql$
  select 1 from public.decide_match(%L::uuid, 'maybe')
$sql$, (select f.v from public._fixture f where f.k = 'v_c1_offer')));

select public._probe('invented_offer', $sql$
  select 1 from public.decide_match(
    '13ffffff-0000-0000-0000-0000000000ff'::uuid, 'hi')
$sql$);

-- V says hi first. Both facts come from the ONE call that makes the decision:
-- not mutual yet, and therefore no handle. Asking a second time would be
-- P0048, so there is no later opportunity to check the handle for this call.
select public._probe_value('hi_not_yet_mutual', format($sql$
  select d.mutual::text || '|' || coalesce(d.whatsapp, '<null>')
    from public.decide_match(%L::uuid, 'hi') d
$sql$, (select f.v from public._fixture f where f.k = 'v_c1_offer')));

-- ---------------------------------------------------------------------------
-- 4. C1 says hi back: the pair becomes mutual
--
-- C1 has to build their own stack first, because decide_match only accepts an
-- offer the CALLER owns. V qualifies for C1 on the shared artist.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"13a22222-0000-0000-0000-000000000002","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('c1_sees_v', $sql$
  select 1 from public.my_matches() m
   where m.display_name = 'T13 Viewer'
$sql$);

reset role;

insert into public._fixture (k, v)
select 'c1_v_offer', mo.id::text
  from public.match_offers mo
 where mo.viewer_id = '13a22222-0000-0000-0000-000000000002'
   and mo.candidate_id = '13a11111-0000-0000-0000-000000000001';

set local role authenticated;

-- The mutual and the handle arrive together, in the one call that completes
-- the pair. The handle returned is V's, because C1 is the caller here.
select public._probe_value('hi_back_is_mutual', format($sql$
  select d.mutual::text || '|' || coalesce(d.whatsapp, '<null>')
    from public.decide_match(%L::uuid, 'hi') d
$sql$, (select f.v from public._fixture f where f.k = 'c1_v_offer')));

-- And a hello cannot be repeated, mutual or not.
select public._probe('hi_twice_refused', format($sql$
  select 1 from public.decide_match(%L::uuid, 'hi')
$sql$, (select f.v from public._fixture f where f.k = 'c1_v_offer')));

-- ---------------------------------------------------------------------------
-- 5. my_connections() — the durable list
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"13a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('connections_count', $sql$
  select 1 from public.my_connections()
$sql$);

select public._probe_value('connections_name', $sql$
  select c.display_name from public.my_connections() c
$sql$);

select public._probe_value('connections_whatsapp', $sql$
  select c.whatsapp from public.my_connections() c
$sql$);

select public._probe_value('connections_instagram', $sql$
  select c.instagram from public.my_connections() c
$sql$);

select public._probe_value('connections_photo_not_null', $sql$
  select (c.photo_path is not null)::text from public.my_connections() c
$sql$);

-- C2 has no connection at all, so the list is empty rather than refused.
set local request.jwt.claims =
  '{"sub":"13a33333-0000-0000-0000-000000000003","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_count('connections_empty_for_others', $sql$
  select 1 from public.my_connections()
$sql$);

-- ---------------------------------------------------------------------------
-- 6. can_view_photo() and the matched-pair branch
--
-- C1's slot 2 is 'matches'. V is now a mutual match and must see it; C2 is not
-- and must not. C1's slot 1 is 'everyone' and is visible to both.
-- ---------------------------------------------------------------------------
select public._probe_value('c2_cannot_see_matches_photo', $sql$
  select public.can_view_photo(
    '13a22222-0000-0000-0000-000000000002/'
      || '13f22222-0000-0000-0000-000000000022.webp')::text
$sql$);

select public._probe_value('c2_can_see_everyone_photo', $sql$
  select public.can_view_photo(
    '13a22222-0000-0000-0000-000000000002/'
      || '13f22222-0000-0000-0000-000000000002.webp')::text
$sql$);

set local request.jwt.claims =
  '{"sub":"13a11111-0000-0000-0000-000000000001","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('match_can_see_matches_photo', $sql$
  select public.can_view_photo(
    '13a22222-0000-0000-0000-000000000002/'
      || '13f22222-0000-0000-0000-000000000022.webp')::text
$sql$);

-- ---------------------------------------------------------------------------
-- 7. meet_someone is stripped for a viewer who did not choose it
--
-- C3 has intents {network}. C1 is in C3's stack on the shared Afrobeats, and
-- C1's meet_someone must not reach them.
-- ---------------------------------------------------------------------------
set local request.jwt.claims =
  '{"sub":"13a44444-0000-0000-0000-000000000004","role":"authenticated"}';

reset role;
set local role authenticated;

select public._probe_value('intents_meet_someone_hidden', $sql$
  select ('meet_someone' = any(m.intents))::text
    from public.my_matches() m
   where m.display_name = 'T13 Cand One'
$sql$);

-- Ruling 3, directly. V passed C3 earlier. C3 must still see V, because
-- hiding them is how a silent pass stops being silent.
select public._probe_count('passer_still_visible', $sql$
  select 1 from public.my_matches() m
   where m.display_name = 'T13 Viewer'
$sql$);

-- An offer from somebody else's stack is not decidable, and gets the same
-- answer an invented id gets, so nothing is learned either way.
select public._probe('other_viewers_offer', format($sql$
  select 1 from public.decide_match(%L::uuid, 'hi')
$sql$, (select f.v from public._fixture f where f.k = 'v_c1_offer')));

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'stack_size'),
  '3',
  'the stack holds the three candidates that share music with the viewer'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'stack_rank1_name'),
  'T13 Cand One',
  'rank 1 is the highest-scoring candidate'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'stack_rank2_name'),
  'T13 Cand Two',
  'one shared song (4) outranks two shared genres (2): the weights are applied'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'stack_rank1_reason'),
  'You both follow T13 Act One',
  'a shared artist is the reason, named'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'reason_song'),
  'You both pinned T13 Song One',
  'a shared pinned song is the reason when there is no shared artist'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'reason_genre'),
  'You both like Afrobeats',
  'a shared genre is the reason when there is neither artist nor song'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'excl_intent_only'),
  '0',
  'intent overlap alone does not put anybody in the stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'excl_no_photo'),
  '0',
  'a candidate with no photo is not in the stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'excl_matches_only_photo'),
  '0',
  'a candidate whose only photo is matches-only is not in the stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'excl_name_not_set'),
  '0',
  'a candidate who never set a display name is not in the stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'no_candidate_id'),
  '42703',
  'my_matches has no candidate_id column to select'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'rank1_photo_path'),
  '13a22222-0000-0000-0000-000000000002/13f22222-0000-0000-0000-000000000002.webp',
  'the card carries the lowest-numbered photo a stranger may see'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'intents_meet_someone_shown'),
  'true',
  'meet_someone is shown to a viewer who chose it too'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'new_cols_unverified'),
  'false|{}',
  '0037: an unverified candidate with nothing filled in reads verified false and an empty skills list'
);

insert into _tap (line)
select is(
  pg_get_function_result('public.my_matches()'::regprocedure),
  'TABLE(offer_id uuid, rank integer, display_name text, photo_path text, reason text, genres text[], intents text[], verified boolean, department text, level text, music_skills text[], prompt_key text, prompt_answer text)',
  '0037: my_matches also returns verified, department, level, music_skills, prompt_key and prompt_answer'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cache_stable'),
  'true',
  'a second call inside the 24-hour window returns the same offer, not a rebuild'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'no_photo_refused'),
  'P0046',
  'a member with no photo cannot browse matches either'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'non_member_refused'),
  'P0031',
  'a signed-in user with no profile is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'pass_not_mutual'),
  'false',
  'a pass is never mutual'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'stack_after_pass'),
  '2',
  'the stack shrinks by one after a pass and does not top up'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'passed_person_gone'),
  '0',
  'the passed candidate is gone from the stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'pass_is_final'),
  'P0048',
  'a pass cannot be taken back or changed'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'bad_decision_value'),
  '22023',
  'a decision outside pass and hi is refused before anything is written'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'invented_offer'),
  'P0047',
  'an offer id that belongs to nobody is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'hi_not_yet_mutual'),
  'false|<null>',
  'the first hello is not a match, and hands back no handle'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c1_sees_v'),
  '1',
  'the other person sees the viewer in their own stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'hi_back_is_mutual'),
  'true|+2348098765432',
  'the second hello makes the pair mutual and returns the handle in the same call'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'hi_twice_refused'),
  'P0048',
  'a hello cannot be repeated, even once the pair is mutual'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'connections_count'),
  '1',
  'the mutual pair appears in my_connections exactly once'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'connections_name'),
  'T13 Cand One',
  'a connection carries the other person''s display name'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'connections_whatsapp'),
  '+2348012345678',
  'a connection carries the WhatsApp number'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'connections_instagram'),
  't13_cand_one',
  'a connection carries the Instagram handle'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'connections_photo_not_null'),
  'true',
  'a connection carries a photo path'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'connections_empty_for_others'),
  '0',
  'somebody with no mutual hello has no connections, and is not refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c2_cannot_see_matches_photo'),
  'false',
  'a member who is not a mutual match cannot see a matches-only photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'c2_can_see_everyone_photo'),
  'true',
  'an everyone photo is still visible to any member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'match_can_see_matches_photo'),
  'true',
  'a mutual match can see a matches-only photo'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'intents_meet_someone_hidden'),
  'false',
  'meet_someone is stripped for a viewer who did not choose it'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'passer_still_visible'),
  '1',
  'somebody who passed you still appears in your own stack'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'other_viewers_offer'),
  'P0047',
  'an offer from somebody else''s stack is not decidable'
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
