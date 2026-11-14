-- Ambient tap rate: how often the music band on the matches screen leads
-- somebody to open the artist.
--
-- READ-ONLY. Run it in the Supabase SQL Editor. It writes nothing, it needs
-- migration 0028 (track_plays.source and ambient_taps), and it returns counts
-- only: no user id and no email appears anywhere in the output.
--
-- HOW TO USE
--   1. Change the number on the line marked <<< CHANGE THIS.
--   2. Run the whole script.
--   3. The first row is every artist together; the rest are per artist, the
--      busiest first.
--
-- WHAT THE COLUMNS MEAN
--   ambient_plays       ambient plays logged in the window (source = 'ambient',
--                       so each one already passed the 30 second rule and the
--                       30 minute dedupe in record_ambient_play)
--   distinct_listeners  different members behind those plays
--   taps                artist-name taps logged in the window. At most one per
--                       member, per track, per Lagos day (ambient_taps)
--   distinct_tappers    different members behind those taps
--   tap_rate            taps / ambient_plays, to four decimals. Null when there
--                       were no ambient plays.
--
-- READING IT HONESTLY
--   * A tap is logged when the member OPENS the artist, which can happen
--     before the 30 second play threshold has logged. So taps can exceed
--     ambient_plays for an artist and the rate can pass 1. That is not a bug.
--   * The window is "the last N days up to now" for both plays and taps, not
--     calendar Lagos days.
--   * The "ALL ARTISTS" distinct counts are distinct across the whole window.
--     They are NOT the sum of the per-artist rows: one member who heard three
--     artists is one listener overall and three in the rows.
--   * This rate is the gate for any future paid placement (docs/DECISIONS.md,
--     ambient item 3). No threshold is set until there is beta data.

with params as (
  select 7 as days            -- <<< CHANGE THIS: how many days back to look
),

plays as (
  select tp.user_id, tp.track_id, t.artist_id
    from public.track_plays tp
    join public.tracks t on t.id = tp.track_id
    cross join params
   where tp.source = 'ambient'
     and tp.played_at >= now() - make_interval(days => params.days)
),

taps as (
  select tap.user_id, tap.track_id, t.artist_id
    from public.ambient_taps tap
    join public.tracks t on t.id = tap.track_id
    cross join params
   where tap.created_at >= now() - make_interval(days => params.days)
),

per_artist_plays as (
  select artist_id,
         count(*)                as ambient_plays,
         count(distinct user_id) as distinct_listeners
    from plays
   group by artist_id
),

per_artist_taps as (
  select artist_id,
         count(*)                as taps,
         count(distinct user_id) as distinct_tappers
    from taps
   group by artist_id
),

per_artist as (
  select coalesce(p.artist_id, t.artist_id) as artist_id,
         coalesce(p.ambient_plays, 0)       as ambient_plays,
         coalesce(p.distinct_listeners, 0)  as distinct_listeners,
         coalesce(t.taps, 0)                as taps,
         coalesce(t.distinct_tappers, 0)    as distinct_tappers
    from per_artist_plays p
    full join per_artist_taps t on t.artist_id = p.artist_id
),

overall as (
  select 0 as sort_group,
         'ALL ARTISTS'::text                              as scope,
         (select count(*) from plays)                     as ambient_plays,
         (select count(distinct user_id) from plays)      as distinct_listeners,
         (select count(*) from taps)                      as taps,
         (select count(distinct user_id) from taps)       as distinct_tappers
),

by_artist as (
  select 1 as sort_group,
         a.artist_name::text as scope,
         pa.ambient_plays,
         pa.distinct_listeners,
         pa.taps,
         pa.distinct_tappers
    from per_artist pa
    join public.artists a on a.id = pa.artist_id
)

select scope,
       ambient_plays,
       distinct_listeners,
       taps,
       distinct_tappers,
       round(taps::numeric / nullif(ambient_plays, 0), 4) as tap_rate
  from (
    select * from overall
    union all
    select * from by_artist
  ) r
 order by sort_group, ambient_plays desc, scope;
