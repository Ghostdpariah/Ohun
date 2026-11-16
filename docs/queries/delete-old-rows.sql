-- Delete behavioural log rows older than 12 months.
--
-- RUN BY HAND in the Supabase SQL Editor. It is not scheduled: nothing is old
-- enough to need it for a year after the beta starts, and a scheduled delete of
-- the log the beta is measured from is not something to set up before it is
-- needed (docs/POST_BETA.md).
--
-- THREE TABLES, ONE RULE
--   track_plays    the listening log (0012, source added in 0028)
--   ambient_taps   artist-name taps from the ambient band (0028)
--   app_events     retention events (0031)
-- All three are behavioural records of a person, and the privacy draft promises
-- nothing is kept longer than the product needs. They cascade from the member
-- and from the track, so a deleted account has already taken its own rows.
--
-- WHAT IT COSTS
--   * The chart is computed from track_plays and compares two weeks, so it never
--     reads anything near 12 months old.
--   * The ambient tap rate (docs/queries/ambient-tap-rate.sql) and any retention
--     reading of app_events lose everything before the cutoff. Run your analysis
--     first if you want a number from the old rows.
--
-- HOW TO USE
--   1. Run this file as it stands. It only COUNTS what would go.
--   2. If the counts look right, remove the "-- " from the start of each line of
--      the DELETE statement at the bottom, and run the file again. It reports
--      how many rows each table lost.
--   Deleting is not undoable. There is no soft delete.

-- STEP 1: what would be deleted
select 'track_plays'  as table_name, count(*) as rows_older_than_12_months
  from public.track_plays
 where played_at < now() - interval '12 months'
union all
select 'ambient_taps', count(*)
  from public.ambient_taps
 where created_at < now() - interval '12 months'
union all
select 'app_events', count(*)
  from public.app_events
 where created_at < now() - interval '12 months';

-- STEP 2: delete it (uncomment every line below, then run the file again)
-- with plays as (
--   delete from public.track_plays
--    where played_at < now() - interval '12 months'
--   returning 1
-- ),
-- taps as (
--   delete from public.ambient_taps
--    where created_at < now() - interval '12 months'
--   returning 1
-- ),
-- events as (
--   delete from public.app_events
--    where created_at < now() - interval '12 months'
--   returning 1
-- )
-- select (select count(*) from plays)  as track_plays_deleted,
--        (select count(*) from taps)   as ambient_taps_deleted,
--        (select count(*) from events) as app_events_deleted;
