-- pgTAP: the weekly chart, the events and my_track_stats() (0031).
--
-- Run as `begin;` plus this file, in the SQL editor with "Run without RLS". It
-- ends by raising on purpose, which prints the report and rolls everything back
-- (docs/WORKFLOW.md).
--
-- What it proves
--   * app_events: the closed set of three events; at most one per member per
--     Lagos day, and per platform for handle_tapped; 22023 for anything else; a
--     detail that is not a platform cannot be stored even by the owner, so no
--     event can ever hold another person's id; P0031 for a non-member and for a
--     suspended member; no client privilege of any kind on the table; RLS on and
--     no policies; the exact column list; the log cascades with the member.
--   * the chart, tested through the private helpers so the data can live in
--     years nobody has played anything in and the real database cannot leak in:
--     the order (listeners, plays, saves, earliest published, id), the exclusions
--     (ambient, the artist's own plays and saves, a suspended listener, a
--     suspended artist, taken down, removed), hiding BEFORE ranking so the
--     places close up for the viewer who blocked an artist, a blocked listener
--     still counting, movement and "new", no badges when there is no week
--     before, a half-open window, the cap of 20, and the ready flag.
--   * weekly_chart() and chart_week() against the real clock: that the window
--     is the last COMPLETED Lagos week, Monday to Sunday, and who may call them.
--   * my_track_stats() no longer counts the artist's own plays.
--
-- How the chart is reached
--   The helpers in `private` have no client grant, so the chart cases call them
--   as the owner with the request identity set to a member (that is all
--   private.is_hidden_from_me() reads). The probe names say whose view it is.
--
-- Known and accepted
--   * The weekly_chart() cases use the real clock and the real database. They
--     assume fewer than 20 tracks in the dev database were each played by more
--     than three different members last week; if not, the fixture tracks fall
--     below the cap and those cases read empty. The cap itself is tested in a
--     window no real data can be in.
--   * The Lagos midnight rollover is not exercised: the day is whatever
--     (now() at time zone 'Africa/Lagos')::date says, and the test asserts that.
--   * The app calls (active_day on open, matches_opened, handle_tapped) and the
--     /chart screen are app code.
--
-- Plan: 84.

create extension if not exists pgtap with schema extensions;

create temp table _tap (n serial, line text);

set search_path = public, extensions;

select plan(84);

-- ---------------------------------------------------------------------------
-- Fixtures
--
--   V, W        viewers. V has blocked AH (an artist) and BL (a listener); W none
--   L1 to L4    listeners
--   SL, AS      a suspended listener and a suspended artist
--   BL          a listener V has blocked
--   AR, AO, AX  artists; AO is played by its own artist
--   AH          an artist V has blocked
--   DEL         a member who leaves, for the cascade
--   NM          signed in with NO profile
--
-- The ladder, in the week that ends at 2031-03-10 (Lagos), best first:
--   TA 4 listeners; TB 3 listeners and 5 plays; TC 3 and 3 plays and 2 saves;
--   TE, TF, TD 3, 3 and 1 save, which only created_at and then the id can split;
--   TQ, TBL, TSL 2 listeners and 2 plays, split by created_at; TO, TMIX 1 and 1.
--   TH, visible only to W, has 3 listeners and 6 plays and sits second.
-- ---------------------------------------------------------------------------
delete from public.referral_links
 where owner_id in (
   '18a00001-0000-0000-0000-000000000001',
   '18a00002-0000-0000-0000-000000000002',
   '18a00003-0000-0000-0000-000000000003',
   '18a00004-0000-0000-0000-000000000004',
   '18a00005-0000-0000-0000-000000000005',
   '18a00006-0000-0000-0000-000000000006',
   '18a00007-0000-0000-0000-000000000007',
   '18a00008-0000-0000-0000-000000000008',
   '18a00009-0000-0000-0000-000000000009',
   '18a0000a-0000-0000-0000-00000000000a',
   '18a0000b-0000-0000-0000-00000000000b',
   '18a0000c-0000-0000-0000-00000000000c',
   '18a0000d-0000-0000-0000-00000000000d',
   '18a0000e-0000-0000-0000-00000000000e',
   '18b0000f-0000-0000-0000-00000000000f'
 );

delete from public.artists
 where id in (
   '18a00009-0000-0000-0000-000000000009',
   '18a0000a-0000-0000-0000-00000000000a',
   '18a0000b-0000-0000-0000-00000000000b',
   '18a0000c-0000-0000-0000-00000000000c',
   '18a0000d-0000-0000-0000-00000000000d'
 );

delete from auth.users
 where id in (
   '18a00001-0000-0000-0000-000000000001',
   '18a00002-0000-0000-0000-000000000002',
   '18a00003-0000-0000-0000-000000000003',
   '18a00004-0000-0000-0000-000000000004',
   '18a00005-0000-0000-0000-000000000005',
   '18a00006-0000-0000-0000-000000000006',
   '18a00007-0000-0000-0000-000000000007',
   '18a00008-0000-0000-0000-000000000008',
   '18a00009-0000-0000-0000-000000000009',
   '18a0000a-0000-0000-0000-00000000000a',
   '18a0000b-0000-0000-0000-00000000000b',
   '18a0000c-0000-0000-0000-00000000000c',
   '18a0000d-0000-0000-0000-00000000000d',
   '18a0000e-0000-0000-0000-00000000000e',
   '18b0000f-0000-0000-0000-00000000000f'
 );

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '18a00001-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 't18.1@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a00002-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 't18.2@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a00003-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 't18.3@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a00004-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 't18.4@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a00005-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 't18.5@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a00006-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 't18.6@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a00007-0000-0000-0000-000000000007', 'authenticated', 'authenticated', 't18.7@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a00008-0000-0000-0000-000000000008', 'authenticated', 'authenticated', 't18.8@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a00009-0000-0000-0000-000000000009', 'authenticated', 'authenticated', 't18.9@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a0000a-0000-0000-0000-00000000000a', 'authenticated', 'authenticated', 't18.10@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a0000b-0000-0000-0000-00000000000b', 'authenticated', 'authenticated', 't18.11@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a0000c-0000-0000-0000-00000000000c', 'authenticated', 'authenticated', 't18.12@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a0000d-0000-0000-0000-00000000000d', 'authenticated', 'authenticated', 't18.13@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18a0000e-0000-0000-0000-00000000000e', 'authenticated', 'authenticated', 't18.14@example.edu', '', now(), now(), now()),
  ('00000000-0000-0000-0000-000000000000', '18b0000f-0000-0000-0000-00000000000f', 'authenticated', 'authenticated', 't18.15@example.edu', '', now(), now(), now());

insert into public.profiles
  (id, display_name, display_name_set, genres, intents, is_manager, is_admin, suspended_at)
values
  ('18a00001-0000-0000-0000-000000000001', 'T18 Viewer', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a00002-0000-0000-0000-000000000002', 'T18 Watcher', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a00003-0000-0000-0000-000000000003', 'T18 Listener 1', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a00004-0000-0000-0000-000000000004', 'T18 Listener 2', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a00005-0000-0000-0000-000000000005', 'T18 Listener 3', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a00006-0000-0000-0000-000000000006', 'T18 Listener 4', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a00007-0000-0000-0000-000000000007', 'T18 Suspended Listener', true, array['Afrobeats']::text[], '{}'::text[], false, false, now()),
  ('18a00008-0000-0000-0000-000000000008', 'T18 Blocked Listener', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a00009-0000-0000-0000-000000000009', 'T18 Artist R', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a0000a-0000-0000-0000-00000000000a', 'T18 Artist O', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a0000b-0000-0000-0000-00000000000b', 'T18 Artist X', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a0000c-0000-0000-0000-00000000000c', 'T18 Artist H', true, array['Afrobeats']::text[], '{}'::text[], false, false, null),
  ('18a0000d-0000-0000-0000-00000000000d', 'T18 Suspended Artist', true, array['Afrobeats']::text[], '{}'::text[], false, false, now()),
  ('18a0000e-0000-0000-0000-00000000000e', 'T18 Leaver', true, array['Afrobeats']::text[], '{}'::text[], false, false, null);

insert into public.artists (id, artist_name)
values
  ('18a00009-0000-0000-0000-000000000009', 'T18 Act 1'),
  ('18a0000a-0000-0000-0000-00000000000a', 'T18 Act 2'),
  ('18a0000b-0000-0000-0000-00000000000b', 'T18 Act 3'),
  ('18a0000c-0000-0000-0000-00000000000c', 'T18 Act 4'),
  ('18a0000d-0000-0000-0000-00000000000d', 'T18 Act 5');

insert into public.tracks
  (id, artist_id, title, genre, audio_path, size_bytes, rights_confirmed_at, status, created_at)
select
  v.id::uuid, v.artist::uuid, v.title, 'Gospel',
  v.artist || '/' || gen_random_uuid()::text || '.mp3',
  1024, now(), v.status, v.created_at::timestamptz
from (values
  ('18c00001-0000-0000-0000-000000000001', '18a00009-0000-0000-0000-000000000009', 'TA', 'published', '2030-06-01 00:00:00+00'),
  ('18c00002-0000-0000-0000-000000000002', '18a00009-0000-0000-0000-000000000009', 'TB', 'published', '2030-06-01 00:00:00+00'),
  ('18c00003-0000-0000-0000-000000000003', '18a00009-0000-0000-0000-000000000009', 'TC', 'published', '2030-01-06 00:00:00+00'),
  ('18c00004-0000-0000-0000-000000000004', '18a00009-0000-0000-0000-000000000009', 'TD', 'published', '2030-01-02 00:00:00+00'),
  ('18c00005-0000-0000-0000-000000000005', '18a00009-0000-0000-0000-000000000009', 'TE', 'published', '2030-01-01 00:00:00+00'),
  ('18c00006-0000-0000-0000-000000000006', '18a00009-0000-0000-0000-000000000009', 'TF', 'published', '2030-01-01 00:00:00+00'),
  ('18c00007-0000-0000-0000-000000000007', '18a00009-0000-0000-0000-000000000009', 'TQ', 'published', '2030-01-01 00:00:00+00'),
  ('18c00008-0000-0000-0000-000000000008', '18a0000a-0000-0000-0000-00000000000a', 'TO', 'published', '2030-01-03 00:00:00+00'),
  ('18c00009-0000-0000-0000-000000000009', '18a0000a-0000-0000-0000-00000000000a', 'TOO', 'published', '2030-06-01 00:00:00+00'),
  ('18c0000a-0000-0000-0000-00000000000a', '18a0000b-0000-0000-0000-00000000000b', 'TMIX', 'published', '2030-01-04 00:00:00+00'),
  ('18c0000b-0000-0000-0000-00000000000b', '18a0000b-0000-0000-0000-00000000000b', 'TAMB', 'published', '2030-06-01 00:00:00+00'),
  ('18c0000c-0000-0000-0000-00000000000c', '18a00009-0000-0000-0000-000000000009', 'TSL', 'published', '2030-01-05 00:00:00+00'),
  ('18c0000d-0000-0000-0000-00000000000d', '18a0000b-0000-0000-0000-00000000000b', 'TSUS', 'published', '2030-06-01 00:00:00+00'),
  ('18c0000e-0000-0000-0000-00000000000e', '18a00009-0000-0000-0000-000000000009', 'TBL', 'published', '2030-01-03 00:00:00+00'),
  ('18c0000f-0000-0000-0000-00000000000f', '18a0000c-0000-0000-0000-00000000000c', 'TH', 'published', '2030-06-01 00:00:00+00'),
  ('18c00010-0000-0000-0000-000000000010', '18a0000d-0000-0000-0000-00000000000d', 'TS', 'published', '2030-06-01 00:00:00+00'),
  ('18c00011-0000-0000-0000-000000000011', '18a0000b-0000-0000-0000-00000000000b', 'TTD', 'taken_down', '2030-06-01 00:00:00+00'),
  ('18c00012-0000-0000-0000-000000000012', '18a0000b-0000-0000-0000-00000000000b', 'TRM', 'removed', '2030-06-01 00:00:00+00'),
  ('18c00013-0000-0000-0000-000000000013', '18a00009-0000-0000-0000-000000000009', 'TPW', 'published', '2030-06-01 00:00:00+00'),
  ('18c00014-0000-0000-0000-000000000014', '18a00009-0000-0000-0000-000000000009', 'RW1', 'published', '2030-06-01 00:00:00+00'),
  ('18c00015-0000-0000-0000-000000000015', '18a00009-0000-0000-0000-000000000009', 'RW2', 'published', '2030-06-01 00:00:00+00'),
  ('18c00016-0000-0000-0000-000000000016', '18a00009-0000-0000-0000-000000000009', 'RW3', 'published', '2030-06-01 00:00:00+00'),
  ('18c00017-0000-0000-0000-000000000017', '18a0000b-0000-0000-0000-00000000000b', 'TB1', 'published', '2030-03-01 00:00:00+00'),
  ('18c00018-0000-0000-0000-000000000018', '18a0000b-0000-0000-0000-00000000000b', 'TB2', 'published', '2030-03-02 00:00:00+00'),
  ('18c00019-0000-0000-0000-000000000019', '18a0000b-0000-0000-0000-00000000000b', 'TB3', 'published', '2030-03-03 00:00:00+00'),
  ('18c0001a-0000-0000-0000-00000000001a', '18a0000b-0000-0000-0000-00000000000b', 'TB4', 'published', '2030-03-04 00:00:00+00'),
  ('18c0001f-0000-0000-0000-00000000001f', '18a0000b-0000-0000-0000-00000000000b', 'LIM01', 'published', '2030-02-01 00:01:00+00'),
  ('18c00020-0000-0000-0000-000000000020', '18a0000b-0000-0000-0000-00000000000b', 'LIM02', 'published', '2030-02-01 00:02:00+00'),
  ('18c00021-0000-0000-0000-000000000021', '18a0000b-0000-0000-0000-00000000000b', 'LIM03', 'published', '2030-02-01 00:03:00+00'),
  ('18c00022-0000-0000-0000-000000000022', '18a0000b-0000-0000-0000-00000000000b', 'LIM04', 'published', '2030-02-01 00:04:00+00'),
  ('18c00023-0000-0000-0000-000000000023', '18a0000b-0000-0000-0000-00000000000b', 'LIM05', 'published', '2030-02-01 00:05:00+00'),
  ('18c00024-0000-0000-0000-000000000024', '18a0000b-0000-0000-0000-00000000000b', 'LIM06', 'published', '2030-02-01 00:06:00+00'),
  ('18c00025-0000-0000-0000-000000000025', '18a0000b-0000-0000-0000-00000000000b', 'LIM07', 'published', '2030-02-01 00:07:00+00'),
  ('18c00026-0000-0000-0000-000000000026', '18a0000b-0000-0000-0000-00000000000b', 'LIM08', 'published', '2030-02-01 00:08:00+00'),
  ('18c00027-0000-0000-0000-000000000027', '18a0000b-0000-0000-0000-00000000000b', 'LIM09', 'published', '2030-02-01 00:09:00+00'),
  ('18c00028-0000-0000-0000-000000000028', '18a0000b-0000-0000-0000-00000000000b', 'LIM10', 'published', '2030-02-01 00:10:00+00'),
  ('18c00029-0000-0000-0000-000000000029', '18a0000b-0000-0000-0000-00000000000b', 'LIM11', 'published', '2030-02-01 00:11:00+00'),
  ('18c0002a-0000-0000-0000-00000000002a', '18a0000b-0000-0000-0000-00000000000b', 'LIM12', 'published', '2030-02-01 00:12:00+00'),
  ('18c0002b-0000-0000-0000-00000000002b', '18a0000b-0000-0000-0000-00000000000b', 'LIM13', 'published', '2030-02-01 00:13:00+00'),
  ('18c0002c-0000-0000-0000-00000000002c', '18a0000b-0000-0000-0000-00000000000b', 'LIM14', 'published', '2030-02-01 00:14:00+00'),
  ('18c0002d-0000-0000-0000-00000000002d', '18a0000b-0000-0000-0000-00000000000b', 'LIM15', 'published', '2030-02-01 00:15:00+00'),
  ('18c0002e-0000-0000-0000-00000000002e', '18a0000b-0000-0000-0000-00000000000b', 'LIM16', 'published', '2030-02-01 00:16:00+00'),
  ('18c0002f-0000-0000-0000-00000000002f', '18a0000b-0000-0000-0000-00000000000b', 'LIM17', 'published', '2030-02-01 00:17:00+00'),
  ('18c00030-0000-0000-0000-000000000030', '18a0000b-0000-0000-0000-00000000000b', 'LIM18', 'published', '2030-02-01 00:18:00+00'),
  ('18c00031-0000-0000-0000-000000000031', '18a0000b-0000-0000-0000-00000000000b', 'LIM19', 'published', '2030-02-01 00:19:00+00'),
  ('18c00032-0000-0000-0000-000000000032', '18a0000b-0000-0000-0000-00000000000b', 'LIM20', 'published', '2030-02-01 00:20:00+00'),
  ('18c00033-0000-0000-0000-000000000033', '18a0000b-0000-0000-0000-00000000000b', 'LIM21', 'published', '2030-02-01 00:21:00+00'),
  ('18c00034-0000-0000-0000-000000000034', '18a0000b-0000-0000-0000-00000000000b', 'LIM22', 'published', '2030-02-01 00:22:00+00')
) as v (id, artist, title, status, created_at);

insert into public.blocks (blocker_id, blocked_id)
values ('18a00001-0000-0000-0000-000000000001', '18a0000c-0000-0000-0000-00000000000c'), ('18a00001-0000-0000-0000-000000000001', '18a00008-0000-0000-0000-000000000008');

insert into public.track_plays (user_id, track_id, source, played_at)
values
  ('18a00003-0000-0000-0000-000000000003', '18c00001-0000-0000-0000-000000000001', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00001-0000-0000-0000-000000000001', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00001-0000-0000-0000-000000000001', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00006-0000-0000-0000-000000000006', '18c00001-0000-0000-0000-000000000001', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00002-0000-0000-0000-000000000002', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00002-0000-0000-0000-000000000002', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00002-0000-0000-0000-000000000002', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00002-0000-0000-0000-000000000002', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00002-0000-0000-0000-000000000002', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00003-0000-0000-0000-000000000003', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00003-0000-0000-0000-000000000003', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00003-0000-0000-0000-000000000003', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00004-0000-0000-0000-000000000004', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00004-0000-0000-0000-000000000004', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00004-0000-0000-0000-000000000004', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00005-0000-0000-0000-000000000005', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00005-0000-0000-0000-000000000005', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00005-0000-0000-0000-000000000005', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00006-0000-0000-0000-000000000006', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00006-0000-0000-0000-000000000006', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00006-0000-0000-0000-000000000006', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00007-0000-0000-0000-000000000007', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00007-0000-0000-0000-000000000007', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a0000a-0000-0000-0000-00000000000a', '18c00008-0000-0000-0000-000000000008', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a0000a-0000-0000-0000-00000000000a', '18c00008-0000-0000-0000-000000000008', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a0000a-0000-0000-0000-00000000000a', '18c00008-0000-0000-0000-000000000008', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00008-0000-0000-0000-000000000008', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00008-0000-0000-0000-000000000008', 'ambient', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a0000a-0000-0000-0000-00000000000a', '18c00009-0000-0000-0000-000000000009', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a0000a-0000-0000-0000-00000000000a', '18c00009-0000-0000-0000-000000000009', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0000a-0000-0000-0000-00000000000a', 'ambient', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c0000a-0000-0000-0000-00000000000a', 'ambient', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c0000a-0000-0000-0000-00000000000a', 'ambient', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00006-0000-0000-0000-000000000006', '18c0000a-0000-0000-0000-00000000000a', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0000b-0000-0000-0000-00000000000b', 'ambient', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c0000b-0000-0000-0000-00000000000b', 'ambient', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c0000b-0000-0000-0000-00000000000b', 'ambient', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00006-0000-0000-0000-000000000006', '18c0000b-0000-0000-0000-00000000000b', 'ambient', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0000c-0000-0000-0000-00000000000c', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c0000c-0000-0000-0000-00000000000c', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00007-0000-0000-0000-000000000007', '18c0000c-0000-0000-0000-00000000000c', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00007-0000-0000-0000-000000000007', '18c0000d-0000-0000-0000-00000000000d', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00007-0000-0000-0000-000000000007', '18c0000d-0000-0000-0000-00000000000d', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0000e-0000-0000-0000-00000000000e', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00008-0000-0000-0000-000000000008', '18c0000e-0000-0000-0000-00000000000e', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0000f-0000-0000-0000-00000000000f', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0000f-0000-0000-0000-00000000000f', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c0000f-0000-0000-0000-00000000000f', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c0000f-0000-0000-0000-00000000000f', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c0000f-0000-0000-0000-00000000000f', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c0000f-0000-0000-0000-00000000000f', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00010-0000-0000-0000-000000000010', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00010-0000-0000-0000-000000000010', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00010-0000-0000-0000-000000000010', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00010-0000-0000-0000-000000000010', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00010-0000-0000-0000-000000000010', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00010-0000-0000-0000-000000000010', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00006-0000-0000-0000-000000000006', '18c00010-0000-0000-0000-000000000010', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00006-0000-0000-0000-000000000006', '18c00010-0000-0000-0000-000000000010', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00011-0000-0000-0000-000000000011', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00011-0000-0000-0000-000000000011', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00011-0000-0000-0000-000000000011', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00006-0000-0000-0000-000000000006', '18c00011-0000-0000-0000-000000000011', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00012-0000-0000-0000-000000000012', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00012-0000-0000-0000-000000000012', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00012-0000-0000-0000-000000000012', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00006-0000-0000-0000-000000000006', '18c00012-0000-0000-0000-000000000012', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00002-0000-0000-0000-000000000002', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00002-0000-0000-0000-000000000002', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00002-0000-0000-0000-000000000002', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00006-0000-0000-0000-000000000006', '18c00002-0000-0000-0000-000000000002', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00001-0000-0000-0000-000000000001', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00001-0000-0000-0000-000000000001', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00001-0000-0000-0000-000000000001', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00003-0000-0000-0000-000000000003', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00003-0000-0000-0000-000000000003', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00013-0000-0000-0000-000000000013', 'feed', timestamptz '2031-03-10 00:00:00+01' - interval '10 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00017-0000-0000-0000-000000000017', 'feed', timestamptz '2032-01-05 00:00:00+01'),
  ('18a00003-0000-0000-0000-000000000003', '18c00018-0000-0000-0000-000000000018', 'feed', timestamptz '2032-01-05 00:00:00+01' + interval '7 days' - interval '1 microsecond'),
  ('18a00003-0000-0000-0000-000000000003', '18c00019-0000-0000-0000-000000000019', 'feed', timestamptz '2032-01-05 00:00:00+01' + interval '7 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0001a-0000-0000-0000-00000000001a', 'feed', timestamptz '2032-01-05 00:00:00+01' - interval '1 microsecond'),
  ('18a00003-0000-0000-0000-000000000003', '18c0001f-0000-0000-0000-00000000001f', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00020-0000-0000-0000-000000000020', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00021-0000-0000-0000-000000000021', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00022-0000-0000-0000-000000000022', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00023-0000-0000-0000-000000000023', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00024-0000-0000-0000-000000000024', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00025-0000-0000-0000-000000000025', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00026-0000-0000-0000-000000000026', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00027-0000-0000-0000-000000000027', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00028-0000-0000-0000-000000000028', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00029-0000-0000-0000-000000000029', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0002a-0000-0000-0000-00000000002a', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0002b-0000-0000-0000-00000000002b', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0002c-0000-0000-0000-00000000002c', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0002d-0000-0000-0000-00000000002d', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0002e-0000-0000-0000-00000000002e', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c0002f-0000-0000-0000-00000000002f', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00030-0000-0000-0000-000000000030', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00031-0000-0000-0000-000000000031', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00032-0000-0000-0000-000000000032', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00033-0000-0000-0000-000000000033', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00034-0000-0000-0000-000000000034', 'feed', timestamptz '2033-03-07 00:00:00+01' - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00014-0000-0000-0000-000000000014', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '7 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00014-0000-0000-0000-000000000014', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00014-0000-0000-0000-000000000014', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '1 microsecond'),
  ('18a00006-0000-0000-0000-000000000006', '18c00014-0000-0000-0000-000000000014', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos')),
  ('18a00003-0000-0000-0000-000000000003', '18c00015-0000-0000-0000-000000000015', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos')),
  ('18a00003-0000-0000-0000-000000000003', '18c00015-0000-0000-0000-000000000015', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '7 days' - interval '1 microsecond'),
  ('18a00004-0000-0000-0000-000000000004', '18c00015-0000-0000-0000-000000000015', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos')),
  ('18a00004-0000-0000-0000-000000000004', '18c00015-0000-0000-0000-000000000015', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '7 days' - interval '1 microsecond'),
  ('18a00005-0000-0000-0000-000000000005', '18c00015-0000-0000-0000-000000000015', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos')),
  ('18a00005-0000-0000-0000-000000000005', '18c00015-0000-0000-0000-000000000015', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '7 days' - interval '1 microsecond'),
  ('18a00006-0000-0000-0000-000000000006', '18c00015-0000-0000-0000-000000000015', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos')),
  ('18a00006-0000-0000-0000-000000000006', '18c00015-0000-0000-0000-000000000015', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '7 days' - interval '1 microsecond'),
  ('18a00003-0000-0000-0000-000000000003', '18c00016-0000-0000-0000-000000000016', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '3 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00016-0000-0000-0000-000000000016', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '3 days'),
  ('18a00005-0000-0000-0000-000000000005', '18c00016-0000-0000-0000-000000000016', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '3 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00016-0000-0000-0000-000000000016', 'feed', (date_trunc('week', now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos') - interval '10 days');

insert into public.saved_tracks (user_id, track_id, created_at)
values
  ('18a00003-0000-0000-0000-000000000003', '18c00003-0000-0000-0000-000000000003', timestamptz '2031-03-10 00:00:00+01' - interval '2 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00003-0000-0000-0000-000000000003', timestamptz '2031-03-10 00:00:00+01' - interval '2 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00004-0000-0000-0000-000000000004', timestamptz '2031-03-10 00:00:00+01' - interval '2 days'),
  ('18a00009-0000-0000-0000-000000000009', '18c00004-0000-0000-0000-000000000004', timestamptz '2031-03-10 00:00:00+01' - interval '2 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00005-0000-0000-0000-000000000005', timestamptz '2031-03-10 00:00:00+01' - interval '2 days'),
  ('18a00003-0000-0000-0000-000000000003', '18c00006-0000-0000-0000-000000000006', timestamptz '2031-03-10 00:00:00+01' - interval '2 days'),
  ('18a00004-0000-0000-0000-000000000004', '18c00005-0000-0000-0000-000000000005', timestamptz '2031-03-10 00:00:00+01' - interval '9 days');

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


-- EVENTS: the happy path and the once-a-day rule, as L1
set local request.jwt.claims =
  '{"sub":"18a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_active_first', $sql$
  select public.log_app_event('active_day')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_active_1', coalesce((select count(*) from public.app_events where user_id = '18a00003-0000-0000-0000-000000000003' and name = 'active_day')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"18a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_active_repeat', $sql$
  select public.log_app_event('active_day')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_active_2', coalesce((select count(*) from public.app_events where user_id = '18a00003-0000-0000-0000-000000000003' and name = 'active_day')::text, '<null>');
insert into public._fixture (k, v)
select 'active_day_is_lagos', coalesce((select (event_day = (now() at time zone 'Africa/Lagos')::date)::text from public.app_events where user_id = '18a00003-0000-0000-0000-000000000003' and name = 'active_day')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"18a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_matches_first', $sql$
  select public.log_app_event('matches_opened')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_matches_1', coalesce((select count(*) from public.app_events where user_id = '18a00003-0000-0000-0000-000000000003' and name = 'matches_opened')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"18a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_matches_repeat', $sql$
  select public.log_app_event('matches_opened')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_matches_2', coalesce((select count(*) from public.app_events where user_id = '18a00003-0000-0000-0000-000000000003' and name = 'matches_opened')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"18a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_wa_first', $sql$
  select public.log_app_event('handle_tapped', 'whatsapp')
$sql$);
select public._probe('ev_ig_first', $sql$
  select public.log_app_event('handle_tapped', 'instagram')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_handle_1', coalesce((select count(*) from public.app_events where user_id = '18a00003-0000-0000-0000-000000000003' and name = 'handle_tapped')::text, '<null>');
set local request.jwt.claims =
  '{"sub":"18a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_wa_repeat', $sql$
  select public.log_app_event('handle_tapped', 'whatsapp')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_handle_2', coalesce((select count(*) from public.app_events where user_id = '18a00003-0000-0000-0000-000000000003' and name = 'handle_tapped')::text, '<null>');

-- A different day is a different row: L2 already has an active_day for yesterday
insert into public.app_events (user_id, name, event_day)
values ('18a00004-0000-0000-0000-000000000004', 'active_day', (now() at time zone 'Africa/Lagos')::date - 1);
set local request.jwt.claims =
  '{"sub":"18a00004-0000-0000-0000-000000000004","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_l2_today', $sql$
  select public.log_app_event('active_day')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_l2_active', coalesce((select count(*) from public.app_events where user_id = '18a00004-0000-0000-0000-000000000004' and name = 'active_day')::text, '<null>');

-- One member's events do not touch another's
set local request.jwt.claims =
  '{"sub":"18a00002-0000-0000-0000-000000000002","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_w_active', $sql$
  select public.log_app_event('active_day')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_w_active', coalesce((select count(*) from public.app_events where user_id = '18a00002-0000-0000-0000-000000000002' and name = 'active_day')::text, '<null>');
insert into public._fixture (k, v)
select 'rows_l1_after_w', coalesce((select count(*) from public.app_events where user_id = '18a00003-0000-0000-0000-000000000003' and name = 'active_day')::text, '<null>');

-- The closed set: everything else is refused with 22023 and writes nothing
set local request.jwt.claims =
  '{"sub":"18a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_unknown_name', $sql$
  select public.log_app_event('login')
$sql$);
select public._probe('ev_null_name', $sql$
  select public.log_app_event(null)
$sql$);
select public._probe('ev_handle_no_detail', $sql$
  select public.log_app_event('handle_tapped')
$sql$);
select public._probe('ev_handle_phone', $sql$
  select public.log_app_event('handle_tapped', 'phone')
$sql$);
select public._probe('ev_handle_uuid', $sql$
  select public.log_app_event('handle_tapped', '18a00002-0000-0000-0000-000000000002')
$sql$);
select public._probe('ev_handle_empty', $sql$
  select public.log_app_event('handle_tapped', '')
$sql$);
select public._probe('ev_active_with_detail', $sql$
  select public.log_app_event('active_day', 'whatsapp')
$sql$);
select public._probe('ev_matches_with_detail', $sql$
  select public.log_app_event('matches_opened', 'instagram')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_l1_total', coalesce((select count(*) from public.app_events where user_id = '18a00003-0000-0000-0000-000000000003')::text, '<null>');

-- Who may call it: a signed-in non-member, a suspended member and anon are all refused
set local request.jwt.claims =
  '{"sub":"18b0000f-0000-0000-0000-00000000000f","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_no_profile', $sql$
  select public.log_app_event('active_day')
$sql$);
set local request.jwt.claims =
  '{"sub":"18a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('ev_suspended', $sql$
  select public.log_app_event('active_day')
$sql$);
reset role;
insert into public._fixture (k, v)
select 'rows_sl', coalesce((select count(*) from public.app_events where user_id = '18a00007-0000-0000-0000-000000000007')::text, '<null>');
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('ev_anon', $sql$
  select public.log_app_event('active_day')
$sql$);

-- No client can touch the table, in any direction
set local request.jwt.claims =
  '{"sub":"18a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('tbl_select', $sql$
  select count(*) from public.app_events
$sql$);
select public._probe('tbl_insert', $sql$
  insert into public.app_events (user_id, name) values ('18a00003-0000-0000-0000-000000000003', 'active_day')
$sql$);
select public._probe('tbl_update', $sql$
  update public.app_events set detail = null
$sql$);
select public._probe('tbl_delete', $sql$
  delete from public.app_events
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('tbl_anon_select', $sql$
  select count(*) from public.app_events
$sql$);

-- The CHECKs hold even for the owner, so no path can store an identifier
reset role;
select public._probe('chk_uuid_detail', $sql$
  insert into public.app_events (user_id, name, detail) values ('18a00005-0000-0000-0000-000000000005', 'handle_tapped', '18a00002-0000-0000-0000-000000000002')
$sql$);
select public._probe('chk_handle_null', $sql$
  insert into public.app_events (user_id, name, detail) values ('18a00005-0000-0000-0000-000000000005', 'handle_tapped', null)
$sql$);
select public._probe('chk_active_detail', $sql$
  insert into public.app_events (user_id, name, detail) values ('18a00005-0000-0000-0000-000000000005', 'active_day', 'whatsapp')
$sql$);
select public._probe('chk_unknown_name', $sql$
  insert into public.app_events (user_id, name) values ('18a00005-0000-0000-0000-000000000005', 'login')
$sql$);
select public._probe('chk_duplicate', $sql$
  insert into public.app_events (user_id, name) values ('18a00003-0000-0000-0000-000000000003', 'active_day')
$sql$);

-- It cascades with the member: deleting the account deletes the log
insert into public.app_events (user_id, name) values ('18a0000e-0000-0000-0000-00000000000e', 'active_day');
insert into public._fixture (k, v)
select 'rows_del_before', coalesce((select count(*) from public.app_events where user_id = '18a0000e-0000-0000-0000-00000000000e')::text, '<null>');
delete from auth.users where id = '18a0000e-0000-0000-0000-00000000000e';
insert into public._fixture (k, v)
select 'rows_del_after', coalesce((select count(*) from public.app_events where user_id = '18a0000e-0000-0000-0000-00000000000e')::text, '<null>');

-- THE LADDER (private.chart_ranks over the week that ends at T0), as W who has blocked nobody
reset role;
set local request.jwt.claims =
  '{"sub":"18a00002-0000-0000-0000-000000000002","role":"authenticated"}';
select public._probe_value('ladder_w', $sql$
  select string_agg(tr.title || ':' || m.rank, ',' order by m.rank) from private.chart_ranks(timestamptz '2031-03-10 00:00:00+01' - interval '7 days', timestamptz '2031-03-10 00:00:00+01') m join public.tracks tr on tr.id = m.track_id
$sql$);

-- ...and as V, who has blocked the artist of TH and a listener, BL
reset role;
set local request.jwt.claims =
  '{"sub":"18a00001-0000-0000-0000-000000000001","role":"authenticated"}';
select public._probe_value('ladder_v', $sql$
  select string_agg(tr.title || ':' || m.rank, ',' order by m.rank) from private.chart_ranks(timestamptz '2031-03-10 00:00:00+01' - interval '7 days', timestamptz '2031-03-10 00:00:00+01') m join public.tracks tr on tr.id = m.track_id
$sql$);

-- Movement against the week before, for both
reset role;
set local request.jwt.claims =
  '{"sub":"18a00002-0000-0000-0000-000000000002","role":"authenticated"}';
select public._probe_value('move_w', $sql$
  select string_agg(tr.title || ':' || m.rank || ':' || coalesce(m.previous_rank::text, '-') || ':' || m.is_new, ',' order by m.rank) from private.chart_with_movement(timestamptz '2031-03-10 00:00:00+01') m join public.tracks tr on tr.id = m.track_id
$sql$);
reset role;
set local request.jwt.claims =
  '{"sub":"18a00001-0000-0000-0000-000000000001","role":"authenticated"}';
select public._probe_value('move_v', $sql$
  select string_agg(tr.title || ':' || m.rank || ':' || coalesce(m.previous_rank::text, '-') || ':' || m.is_new, ',' order by m.rank) from private.chart_with_movement(timestamptz '2031-03-10 00:00:00+01') m join public.tracks tr on tr.id = m.track_id
$sql$);

-- Tracks that must never be on it, whoever asks
reset role;
set local request.jwt.claims =
  '{"sub":"18a00002-0000-0000-0000-000000000002","role":"authenticated"}';
select public._probe_value('never_on_chart', $sql$
  select string_agg(tr.title, ',') from private.chart_with_movement(timestamptz '2031-03-10 00:00:00+01') m join public.tracks tr on tr.id = m.track_id where m.track_id in ('18c00009-0000-0000-0000-000000000009', '18c0000b-0000-0000-0000-00000000000b', '18c0000d-0000-0000-0000-00000000000d', '18c00010-0000-0000-0000-000000000010', '18c00011-0000-0000-0000-000000000011', '18c00012-0000-0000-0000-000000000012', '18c00013-0000-0000-0000-000000000013')
$sql$);

-- A half-open window: the first instant is in, the last instant of the window is in, the instant that ends it is not, and the instant before it began is not
select public._probe_value('edges', $sql$
  select string_agg(tr.title || ':' || m.rank, ',' order by m.rank) from private.chart_ranks(timestamptz '2032-01-05 00:00:00+01', timestamptz '2032-01-05 00:00:00+01' + interval '7 days') m join public.tracks tr on tr.id = m.track_id
$sql$);

-- The cap, and the first chart: 22 tracks, no week before
select public._probe_count('cap_rows', $sql$
  select * from private.chart_with_movement(timestamptz '2033-03-07 00:00:00+01')
$sql$);
select public._probe_value('cap_ends', $sql$
  select string_agg(tr.title || ':' || m.rank, ',' order by m.rank) from private.chart_with_movement(timestamptz '2033-03-07 00:00:00+01') m join public.tracks tr on tr.id = m.track_id where tr.title in ('LIM01', 'LIM20', 'LIM21', 'LIM22')
$sql$);
select public._probe_count('first_chart_no_badges', $sql$
  select * from private.chart_with_movement(timestamptz '2033-03-07 00:00:00+01') where previous_rank is not null or is_new
$sql$);

-- Ready: a deliberate play before the date, or not
reset role;
select public._probe_value('ready_false', $sql$
  select private.chart_ready(timestamptz '2000-01-01 00:00:00+00')
$sql$);
select public._probe_value('ready_true', $sql$
  select private.chart_ready(timestamptz '2040-01-01 00:00:00+00')
$sql$);

-- THE PUBLIC FUNCTIONS, against the real last completed Lagos week, as L1
set local request.jwt.claims =
  '{"sub":"18a00003-0000-0000-0000-000000000003","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_count('w_rw1_present', $sql$
  select * from public.weekly_chart() where track_id = '18c00014-0000-0000-0000-000000000014'
$sql$);
select public._probe_count('w_rw2_absent', $sql$
  select * from public.weekly_chart() where track_id = '18c00015-0000-0000-0000-000000000015'
$sql$);
select public._probe_count('w_rw3_has_previous', $sql$
  select * from public.weekly_chart() where track_id = '18c00016-0000-0000-0000-000000000016' and previous_rank is not null
$sql$);
select public._probe_value('w_rw1_is_new', $sql$
  select is_new::text from public.weekly_chart() where track_id = '18c00014-0000-0000-0000-000000000014'
$sql$);
select public._probe_value('w_rw3_is_new', $sql$
  select is_new::text from public.weekly_chart() where track_id = '18c00016-0000-0000-0000-000000000016'
$sql$);
select public._probe_count('week_rows', $sql$
  select * from public.chart_week()
$sql$);
select public._probe_value('week_monday', $sql$
  select extract(isodow from week_start)::text from public.chart_week()
$sql$);
select public._probe_value('week_span', $sql$
  select (week_end - week_start)::text from public.chart_week()
$sql$);
select public._probe_value('week_is_last', $sql$
  select ((week_end + 1) = date_trunc('week', now() at time zone 'Africa/Lagos')::date)::text from public.chart_week()
$sql$);
select public._probe_value('week_ready', $sql$
  select ready::text from public.chart_week()
$sql$);
set local request.jwt.claims =
  '{"sub":"18b0000f-0000-0000-0000-00000000000f","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('w_no_profile', $sql$
  select * from public.weekly_chart()
$sql$);
select public._probe('wk_no_profile', $sql$
  select * from public.chart_week()
$sql$);
set local request.jwt.claims =
  '{"sub":"18a00007-0000-0000-0000-000000000007","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe('w_suspended', $sql$
  select * from public.weekly_chart()
$sql$);
select public._probe('wk_suspended', $sql$
  select * from public.chart_week()
$sql$);
set local request.jwt.claims = '{"role":"anon"}';
reset role;
set local role anon;
select public._probe('w_anon', $sql$
  select * from public.weekly_chart()
$sql$);
select public._probe('wk_anon', $sql$
  select * from public.chart_week()
$sql$);

-- my_track_stats(): the artist's own plays are gone, ambient already was
set local request.jwt.claims =
  '{"sub":"18a0000a-0000-0000-0000-00000000000a","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('stats_to', $sql$
  select plays::text from public.my_track_stats() where track_id = '18c00008-0000-0000-0000-000000000008'
$sql$);
select public._probe_value('stats_too', $sql$
  select plays::text from public.my_track_stats() where track_id = '18c00009-0000-0000-0000-000000000009'
$sql$);
set local request.jwt.claims =
  '{"sub":"18a00009-0000-0000-0000-000000000009","role":"authenticated"}';
reset role;
set local role authenticated;
select public._probe_value('stats_ta', $sql$
  select plays::text from public.my_track_stats() where track_id = '18c00001-0000-0000-0000-000000000001'
$sql$);

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
reset role;

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_active_first'),
  'ok',
  'L1 can log active_day'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_active_1'),
  '1',
  '...which writes one row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_active_repeat'),
  'ok',
  'logging active_day again the same Lagos day is accepted'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_active_2'),
  '1',
  '...and still leaves one row'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'active_day_is_lagos'),
  'true',
  'event_day is the Africa/Lagos date'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_matches_first'),
  'ok',
  'L1 can log matches_opened'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_matches_1'),
  '1',
  '...which writes one row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_matches_repeat'),
  'ok',
  'logging matches_opened again the same day is accepted'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_matches_2'),
  '1',
  '...and still leaves one row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_wa_first'),
  'ok',
  'L1 can log handle_tapped with whatsapp'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_ig_first'),
  'ok',
  'L1 can log handle_tapped with instagram'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_handle_1'),
  '2',
  'one row per platform'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_wa_repeat'),
  'ok',
  'a second whatsapp tap the same day is accepted'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_handle_2'),
  '2',
  '...and writes nothing'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_l2_today'),
  'ok',
  'a member with an active_day for yesterday can log today''s'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_l2_active'),
  '2',
  'a different day is a different row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_w_active'),
  'ok',
  'another member can log active_day'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_w_active'),
  '1',
  '...which writes one row for them'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_l1_after_w'),
  '1',
  '...and does not touch L1''s'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_unknown_name'),
  '22023',
  'an event name outside the closed set is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_null_name'),
  '22023',
  'a null event name is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_handle_no_detail'),
  '22023',
  'handle_tapped without a platform is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_handle_phone'),
  '22023',
  'handle_tapped with a platform outside the set is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_handle_uuid'),
  '22023',
  'handle_tapped with somebody''s id as the detail is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_handle_empty'),
  '22023',
  'handle_tapped with an empty detail is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_active_with_detail'),
  '22023',
  'active_day with a detail is refused'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_matches_with_detail'),
  '22023',
  'matches_opened with a detail is refused'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_l1_total'),
  '4',
  'refusals wrote nothing: L1 has exactly active_day, matches_opened and two handle taps'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_no_profile'),
  'P0031',
  'a signed-in caller with no profile is refused with P0031'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_suspended'),
  'P0031',
  'a suspended member is refused with P0031'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_sl'),
  '0',
  '...and nothing was written for them'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ev_anon'),
  '42501',
  'anon has no EXECUTE'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tbl_select'),
  '42501',
  'a member cannot read app_events'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tbl_insert'),
  '42501',
  'a member cannot insert into app_events'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tbl_update'),
  '42501',
  'a member cannot update app_events'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tbl_delete'),
  '42501',
  'a member cannot delete from app_events'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'tbl_anon_select'),
  '42501',
  'anon cannot read app_events'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'chk_uuid_detail'),
  '23514',
  'even the owner cannot store an id as a detail'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'chk_handle_null'),
  '23514',
  'even the owner cannot store handle_tapped without a platform'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'chk_active_detail'),
  '23514',
  'even the owner cannot store a detail on active_day'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'chk_unknown_name'),
  '23514',
  'even the owner cannot store an unknown event name'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'chk_duplicate'),
  '23505',
  'even the owner cannot store a second active_day for the same member and day'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_del_before'),
  '1',
  'the throwaway member has an event'
);

insert into _tap (line)
select is(
  (select f.v from public._fixture f where f.k = 'rows_del_after'),
  '0',
  'deleting the account deleted it'
);

insert into _tap (line)
select is(
  (((select relrowsecurity from pg_class where oid = 'public.app_events'::regclass)))::text,
  'true',
  'RLS is on for app_events'
);

insert into _tap (line)
select is(
  (((select count(*) from pg_policies where schemaname = 'public' and tablename = 'app_events')))::text,
  '0',
  'app_events has no policies, so RLS denies everything a grant might let through'
);

insert into _tap (line)
select is(
  (((select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns where table_schema = 'public' and table_name = 'app_events')))::text,
  'id,user_id,name,detail,event_day,created_at',
  'app_events has these columns and no other: the only id in a row is the actor''s'
);

insert into _tap (line)
select is(
  (((select bool_or(has_table_privilege(r, 'public.app_events', p)) from unnest(array['anon','authenticated']) r, unnest(array['select','insert','update','delete']) p)))::text,
  'false',
  'neither anon nor authenticated holds any privilege on app_events'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ladder_w'),
  'TA:1,TH:2,TB:3,TC:4,TE:5,TF:6,TD:7,TQ:8,TBL:9,TSL:10,TO:11,TMIX:12',
  'the chart orders by listeners, plays, saves, earliest published and id; leaves out ambient, own plays, a suspended listener''s plays, a suspended artist, a taken-down and a removed track'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ladder_v'),
  'TA:1,TB:2,TC:3,TE:4,TF:5,TD:6,TQ:7,TBL:8,TSL:9,TO:10,TMIX:11',
  'for V, who blocked the artist of TH, that track is gone and the places close up with no gap; a blocked LISTENER still counts (TBL keeps its place)'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'move_w'),
  'TA:1:2:false,TH:2:-:true,TB:3:1:false,TC:4:3:false,TE:5:-:true,TF:6:-:true,TD:7:-:true,TQ:8:-:true,TBL:9:-:true,TSL:10:-:true,TO:11:-:true,TMIX:12:-:true',
  'movement reads the week before: TA was 2nd, TB 1st, TC 3rd; everything else is new; a track that only charted the week before is gone'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'move_v'),
  'TA:1:2:false,TB:2:1:false,TC:3:3:false,TE:4:-:true,TF:5:-:true,TD:6:-:true,TQ:7:-:true,TBL:8:-:true,TSL:9:-:true,TO:10:-:true,TMIX:11:-:true',
  'movement is computed among what V can see, in both weeks'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'never_on_chart'),
  '<null>',
  'own-only, ambient-only, suspended-listener-only, suspended-artist, taken-down, removed and last-week-only tracks are not on the chart'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'edges'),
  'TB1:1,TB2:2',
  'a window includes its first instant and the last instant before its end, and excludes its end and the instant before its start'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cap_rows'),
  '20',
  'the chart is the top 20, not all 22'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'cap_ends'),
  'LIM01:1,LIM20:20',
  '...the 20th place is the last, and places 21 and 22 are not returned'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'first_chart_no_badges'),
  '0',
  'with no chart the week before, nothing is marked New and nothing has a previous rank'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ready_false'),
  'false',
  'no deliberate play before a date means no chart yet'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'ready_true'),
  'true',
  'a deliberate play before the date means the first week has finished'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w_rw1_present'),
  '1',
  'weekly_chart() includes a track played inside the last completed Lagos week, from its first instant to its last'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w_rw2_absent'),
  '0',
  '...and leaves out a track played only at the very start of this week and the very end of the week before'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w_rw3_has_previous'),
  '1',
  'a track that was also played the week before carries a previous rank'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w_rw1_is_new'),
  'true',
  'a track with no plays the week before is new, since that week had a chart'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w_rw3_is_new'),
  'false',
  'a track that was on the week before is not new'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'week_rows'),
  '1',
  'chart_week() returns one row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'week_monday'),
  '1',
  'the week starts on a Monday'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'week_span'),
  '6',
  '...and ends on the Sunday'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'week_is_last'),
  'true',
  '...and that Sunday is the day before this week''s Monday'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'week_ready'),
  'true',
  'chart_week() says a chart exists once a play was logged before this week began'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w_no_profile'),
  'P0031',
  'weekly_chart() refuses a caller with no profile'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'wk_no_profile'),
  'P0031',
  'chart_week() refuses a caller with no profile'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w_suspended'),
  'P0031',
  'weekly_chart() refuses a suspended member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'wk_suspended'),
  'P0031',
  'chart_week() refuses a suspended member'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'w_anon'),
  '42501',
  'anon has no EXECUTE on weekly_chart()'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'wk_anon'),
  '42501',
  'anon has no EXECUTE on chart_week()'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'stats_to'),
  '1',
  'my_track_stats() counts one play on TO: the artist''s own three and the ambient one are gone'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'stats_too'),
  '0',
  'a track played only by its artist shows zero, and still has a row'
);

insert into _tap (line)
select is(
  (select outcome from public._role_probe where case_name = 'stats_ta'),
  '7',
  'other plays are counted as before: TA has seven, across both weeks'
);

insert into _tap (line)
select is(
  (((has_function_privilege('anon', 'public.log_app_event(text, text)', 'execute')::text || ',' || has_function_privilege('authenticated', 'public.log_app_event(text, text)', 'execute')::text)))::text,
  'false,true',
  'EXECUTE on public.log_app_event: anon, then authenticated'
);

insert into _tap (line)
select is(
  (((has_function_privilege('anon', 'public.weekly_chart()', 'execute')::text || ',' || has_function_privilege('authenticated', 'public.weekly_chart()', 'execute')::text)))::text,
  'false,true',
  'EXECUTE on public.weekly_chart: anon, then authenticated'
);

insert into _tap (line)
select is(
  (((has_function_privilege('anon', 'public.chart_week()', 'execute')::text || ',' || has_function_privilege('authenticated', 'public.chart_week()', 'execute')::text)))::text,
  'false,true',
  'EXECUTE on public.chart_week: anon, then authenticated'
);

insert into _tap (line)
select is(
  (((has_function_privilege('anon', 'private.chart_ranks(timestamptz, timestamptz)', 'execute')::text || ',' || has_function_privilege('authenticated', 'private.chart_ranks(timestamptz, timestamptz)', 'execute')::text)))::text,
  'false,false',
  'EXECUTE on private.chart_ranks: anon, then authenticated'
);

insert into _tap (line)
select is(
  (((has_function_privilege('anon', 'private.chart_with_movement(timestamptz)', 'execute')::text || ',' || has_function_privilege('authenticated', 'private.chart_with_movement(timestamptz)', 'execute')::text)))::text,
  'false,false',
  'EXECUTE on private.chart_with_movement: anon, then authenticated'
);

insert into _tap (line)
select is(
  (((has_function_privilege('anon', 'private.chart_ready(timestamptz)', 'execute')::text || ',' || has_function_privilege('authenticated', 'private.chart_ready(timestamptz)', 'execute')::text)))::text,
  'false,false',
  'EXECUTE on private.chart_ready: anon, then authenticated'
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
