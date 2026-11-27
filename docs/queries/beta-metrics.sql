-- Beta metrics: one READ-ONLY query per metric, for a date range.
--
-- WRITTEN 2026-11-17. NOT RUN: nothing here has been executed against any
-- database (there is no local Postgres, and nothing may touch the Supabase project
-- from the app side). Run each one yourself, in the Supabase SQL editor, on the
-- database you are measuring. If one errors, tell me which and what it said.
--
-- UPDATE 2026-11-27: the same metrics now also exist as ONE function,
-- public.beta_numbers(p_from, p_to) (migration 0038), shown at /admin/numbers for managers
-- and admins. The function EXCLUDES MANAGERS as well as admins (this file excludes only
-- admins unless you add the line below) and differs in a few other ways, all listed in the
-- header of 0038. If a number here and a number there disagree, read that header first.
--
-- WHAT THEY ARE
--   * Each numbered query is complete and independent: copy one, paste it into a
--     new SQL editor tab, change the two dates on the line marked <<< CHANGE THIS,
--     run it. Dates are LAGOS calendar days (Africa/Lagos), both ends INCLUDED.
--   * They only SELECT. Nothing is created, updated, deleted or locked.
--   * They return counts and rates and no user id, email, name or handle. The SQL
--     editor runs as the database owner, so row level security does not hide
--     anything from them; the output is aggregate on purpose.
--   * ADMINS ARE EXCLUDED everywhere (profiles.is_admin), so the two of you
--     testing the app does not move a number. Managers who are not admins are
--     counted as members: if a manager should be excluded too, add
--     `and not p.is_manager` where a query says `not p.is_admin`.
--
-- READ THEM HONESTLY (the same spirit as ambient-tap-rate.sql)
--   * A small beta gives small numbers. A rate of 3 out of 4 is not 75%.
--   * "Members" are rows in profiles. A deleted account takes its rows with it
--     (0036), so a deleted member leaves every count, past ones included.
--   * Nothing here knows WHEN somebody finished onboarding: there is no column for
--     it, so the 24-hour clock in query 2 starts at the join.
--   * Nothing here says anything about who a member is. "OAU verified" means one
--     code was read at a student address, no more (CLAUDE.md hard rule 6).
--
-- THE METRICS
--   1  joins                         per day and in total, and by kind of link
--   2  activation                    joined, onboarded, and played on purpose within 24 hours
--   3  day-1 and day-7 return        from the active_day event, matured cohorts only
--   4  matches_opened                members who opened Matches, per day
--   5  mutual matches                pairs where both said hi, and hi to mutual
--   6  handle taps per mutual        WhatsApp and Instagram taps against mutual pairs
--   7  OAU verification rate         verified members against all members
--   8  artists                       applications, approvals, uploads
--   9  ambient tap rate              artist taps against band plays
--   10 reports                       filed, closed, and time to the first action


-- =============================================================================
-- 1. JOINS
-- A join is a profile row: somebody redeemed a link or a code and became a
-- member. By day (Lagos), with the total on the last row, then by kind of link.
-- A member whose link was later deleted, or who came in on a bootstrap invite
-- code, shows as "no link".
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
joined as (
  select p.id,
         (p.created_at at time zone 'Africa/Lagos')::date as join_day,
         l.kind as link_kind
    from public.profiles p
    left join public.referral_links l on l.id = p.referred_by_link
   cross join params
   where not p.is_admin
     and (p.created_at at time zone 'Africa/Lagos')::date
         between params.from_day and params.to_day
)
select coalesce(join_day::text, 'TOTAL') as day,
       count(*) as joins
  from joined
 group by rollup (join_day)
 order by join_day nulls last;

-- 1b. The same joins, by kind of link.
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
)
select coalesce(l.kind, 'no link') as link_kind,
       count(*) as joins
  from public.profiles p
  left join public.referral_links l on l.id = p.referred_by_link
 cross join params
 where not p.is_admin
   and (p.created_at at time zone 'Africa/Lagos')::date
       between params.from_day and params.to_day
 group by l.kind
 order by joins desc;


-- =============================================================================
-- 2. ACTIVATION
-- Cohort: members who JOINED in the range.
--   onboarded  has a chosen display name AND at least one intent. Those are the
--              two things the app's gates make somebody do before the feed
--              opens; the photo step is optional and is not counted.
--   activated  onboarded AND a first DELIBERATE play within 24 hours of joining:
--              a feed play (source = 'feed'), never a band play, which the member
--              did not choose. Each feed play already passed the 30 second rule.
-- The 24 hours start at profiles.created_at, because nothing records when
-- onboarding finished. A member who joined an hour ago and has not had 24 hours
-- yet counts as not activated: for a clean number leave the last day out.
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
cohort as (
  select p.id,
         p.created_at,
         (p.display_name_set and cardinality(p.intents) > 0) as onboarded
    from public.profiles p
   cross join params
   where not p.is_admin
     and (p.created_at at time zone 'Africa/Lagos')::date
         between params.from_day and params.to_day
),
flagged as (
  select c.id,
         c.onboarded,
         c.onboarded and exists (
           select 1
             from public.track_plays tp
            where tp.user_id = c.id
              and tp.source = 'feed'
              and tp.played_at >= c.created_at
              and tp.played_at <  c.created_at + interval '24 hours'
         ) as activated
    from cohort c
)
select count(*)                                        as joined,
       count(*) filter (where onboarded)               as onboarded,
       count(*) filter (where activated)               as activated,
       round(100.0 * count(*) filter (where onboarded)
             / nullif(count(*), 0), 1)                 as pct_of_joined_onboarded,
       round(100.0 * count(*) filter (where activated)
             / nullif(count(*), 0), 1)                 as pct_of_joined_activated,
       round(100.0 * count(*) filter (where activated)
             / nullif(count(*) filter (where onboarded), 0), 1)
                                                       as pct_of_onboarded_activated
  from flagged;


-- =============================================================================
-- 3. DAY-1 AND DAY-7 RETURN
-- Cohort: members who joined in the range. A member "returned on day N" if they
-- have an active_day event (app_events, 0031: once per Lagos day the app was
-- opened and visible) on EXACTLY their join day + N. It is a day-N return, not
-- "any time within N days".
-- Only MATURED members are counted: a member who joined 3 days ago cannot have
-- returned on day 7 yet, so they are in the day-1 row and not in the day-7 row.
-- active_day is only reported by a signed-in, visible app, and only since 0031.
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
cohort as (
  select p.id,
         (p.created_at at time zone 'Africa/Lagos')::date as join_day
    from public.profiles p
   cross join params
   where not p.is_admin
     and (p.created_at at time zone 'Africa/Lagos')::date
         between params.from_day and params.to_day
),
today as (
  select (now() at time zone 'Africa/Lagos')::date as d
),
per_member as (
  select n.day_n,
         c.join_day,
         exists (
           select 1
             from public.app_events e
            where e.user_id = c.id
              and e.name = 'active_day'
              and e.event_day = c.join_day + n.day_n
         ) as returned
    from cohort c
   cross join (values (1), (7)) as n(day_n)
)
select pm.day_n                                                       as day_n,
       count(*) filter (where pm.join_day + pm.day_n <= t.d)          as matured_members,
       count(*) filter (where pm.join_day + pm.day_n <= t.d
                          and pm.returned)                            as returned,
       round(100.0 * count(*) filter (where pm.join_day + pm.day_n <= t.d
                                        and pm.returned)
             / nullif(count(*) filter (where pm.join_day + pm.day_n <= t.d), 0), 1)
                                                                      as pct_returned
  from per_member pm
 cross join today t
 group by pm.day_n, t.d
 order by pm.day_n;


-- =============================================================================
-- 4. MATCHES OPENED
-- matches_opened (app_events, 0031) is logged once per member per Lagos day when
-- they open /matches, whatever state it is in (a no-photo screen counts; a
-- failed read does not). Per day: members active that day (active_day), members
-- who opened Matches, and the share. The last row is the whole range, with
-- DISTINCT members across it (not the sum of the days).
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
ev as (
  select e.user_id, e.name, e.event_day
    from public.app_events e
    join public.profiles p on p.id = e.user_id
   cross join params
   where not p.is_admin
     and e.name in ('active_day', 'matches_opened')
     and e.event_day between params.from_day and params.to_day
),
per_day as (
  select event_day::text as day,
         count(distinct user_id) filter (where name = 'active_day')     as active_members,
         count(distinct user_id) filter (where name = 'matches_opened') as matches_openers
    from ev
   group by event_day
),
whole as (
  select 'RANGE (distinct members)' as day,
         count(distinct user_id) filter (where name = 'active_day')     as active_members,
         count(distinct user_id) filter (where name = 'matches_opened') as matches_openers
    from ev
)
select day, active_members, matches_openers,
       round(100.0 * matches_openers / nullif(active_members, 0), 1) as pct_of_active_opened_matches
  from (select * from per_day union all select * from whole) u
 order by (day like 'RANGE%'), day;


-- =============================================================================
-- 5. MUTUAL MATCHES
-- A mutual match is a pair where BOTH said hi (match_decisions, 0027). It is
-- counted on the day the second hi was said, in Lagos time, once per pair. A pair
-- with an admin in it is left out.
-- Counted AS FORMED: a pair that was later blocked (and so no longer appears in
-- Connections) is still counted here. hi_to_mutual compares hi decisions made in
-- the range with pairs completed in the range, which are not the same people, so
-- read it as a rough rate.
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
mutual as (
  select least(a.created_at, b.created_at)    as first_hi_at,
         greatest(a.created_at, b.created_at) as completed_at
    from public.match_decisions a
    join public.match_decisions b
      on b.viewer_id = a.candidate_id
     and b.candidate_id = a.viewer_id
     and b.decision = 'hi'
    join public.profiles pa on pa.id = a.viewer_id
    join public.profiles pb on pb.id = a.candidate_id
   where a.decision = 'hi'
     and a.viewer_id < a.candidate_id
     and not pa.is_admin
     and not pb.is_admin
),
his as (
  select count(*) as n
    from public.match_decisions d
    join public.profiles p on p.id = d.viewer_id
   cross join params
   where d.decision = 'hi'
     and not p.is_admin
     and (d.created_at at time zone 'Africa/Lagos')::date
         between params.from_day and params.to_day
)
select (select count(*)
          from mutual m
         cross join params
         where (m.completed_at at time zone 'Africa/Lagos')::date
               between params.from_day and params.to_day) as mutual_pairs,
       (select n from his)                                  as hi_decisions,
       round(100.0 * (select count(*)
                        from mutual m
                       cross join params
                       where (m.completed_at at time zone 'Africa/Lagos')::date
                             between params.from_day and params.to_day)
             / nullif((select n from his), 0), 1)           as pct_hi_to_mutual;


-- =============================================================================
-- 6. HANDLE TAPS PER MUTUAL
-- handle_tapped events (app_events, 0031) carry the platform ('whatsapp' or
-- 'instagram') and never whose handle: the link on the mutual screen or on
-- Connections. A member's tap on the same platform is counted once per Lagos day.
-- taps_per_mutual divides the taps in the range by the mutual pairs completed in
-- the range (query 5). Taps in the range can belong to a pair formed before it,
-- so the ratio can pass 2 (two people, a handle each) and is only a rough read.
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
taps as (
  select e.detail, e.user_id
    from public.app_events e
    join public.profiles p on p.id = e.user_id
   cross join params
   where e.name = 'handle_tapped'
     and not p.is_admin
     and e.event_day between params.from_day and params.to_day
),
mutual as (
  select greatest(a.created_at, b.created_at) as completed_at
    from public.match_decisions a
    join public.match_decisions b
      on b.viewer_id = a.candidate_id
     and b.candidate_id = a.viewer_id
     and b.decision = 'hi'
    join public.profiles pa on pa.id = a.viewer_id
    join public.profiles pb on pb.id = a.candidate_id
   where a.decision = 'hi'
     and a.viewer_id < a.candidate_id
     and not pa.is_admin
     and not pb.is_admin
),
pairs as (
  select count(*) as n
    from mutual m
   cross join params
   where (m.completed_at at time zone 'Africa/Lagos')::date
         between params.from_day and params.to_day
)
select (select count(*) from taps)                                       as handle_taps,
       (select count(*) from taps where detail = 'whatsapp')             as whatsapp_taps,
       (select count(*) from taps where detail = 'instagram')            as instagram_taps,
       (select count(distinct user_id) from taps)                        as distinct_tappers,
       (select n from pairs)                                             as mutual_pairs,
       round((select count(*) from taps)::numeric
             / nullif((select n from pairs), 0), 2)                      as taps_per_mutual;


-- =============================================================================
-- 7. OAU VERIFICATION RATE
-- Members who have passed the OAU student-email check (profiles.oau_verified_at,
-- 0037) against all members, as at the END of the last day of the range, plus how
-- many verified DURING the range. A suspended member still counts: they remain a
-- member and their student email stays taken.
-- It says how many members read a code at a student address, nothing else.
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
members as (
  select p.id,
         p.oau_verified_at,
         params.from_day,
         params.to_day
    from public.profiles p
   cross join params
   where not p.is_admin
     and (p.created_at at time zone 'Africa/Lagos')::date <= params.to_day
)
select count(*)                                                     as members,
       count(*) filter (
         where oau_verified_at is not null
           and (oau_verified_at at time zone 'Africa/Lagos')::date <= to_day
       )                                                            as verified,
       count(*) filter (
         where oau_verified_at is not null
           and (oau_verified_at at time zone 'Africa/Lagos')::date between from_day and to_day
       )                                                            as verified_in_range,
       round(100.0 * count(*) filter (
         where oau_verified_at is not null
           and (oau_verified_at at time zone 'Africa/Lagos')::date <= to_day
       ) / nullif(count(*), 0), 1)                                  as pct_verified
  from members;


-- =============================================================================
-- 8. ARTISTS: APPLICATIONS, APPROVALS, UPLOADS
-- One row.
--   applications_filed     artist_applications created in the range
--   approved / declined    decided in the range (a decision can be on an
--                          application filed before it)
--   pending_now            waiting at the moment you run it, whatever the range
--   median_hours_to_decide for applications decided in the range
--   tracks_uploaded        tracks created in the range, by artists who are not admins
--   artists_uploading      different artists behind them
--   approved_who_uploaded  of the artists approved in the range, how many have
--                          uploaded at least one track (ever)
-- Counts only published and removed tracks alike: it is uploads, not what is live.
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
apps as (
  select a.*
    from public.artist_applications a
    join public.profiles p on p.id = a.user_id
   where not p.is_admin
),
ups as (
  select t.artist_id
    from public.tracks t
    join public.profiles p on p.id = t.artist_id
   cross join params
   where not p.is_admin
     and (t.created_at at time zone 'Africa/Lagos')::date
         between params.from_day and params.to_day
),
approved_in_range as (
  select distinct a.user_id
    from apps a
   cross join params
   where a.status = 'approved'
     and (a.decided_at at time zone 'Africa/Lagos')::date
         between params.from_day and params.to_day
)
select (select count(*) from apps a cross join params
         where (a.created_at at time zone 'Africa/Lagos')::date
               between params.from_day and params.to_day)           as applications_filed,
       (select count(*) from apps a cross join params
         where a.status = 'approved'
           and (a.decided_at at time zone 'Africa/Lagos')::date
               between params.from_day and params.to_day)           as approved,
       (select count(*) from apps a cross join params
         where a.status = 'declined'
           and (a.decided_at at time zone 'Africa/Lagos')::date
               between params.from_day and params.to_day)           as declined,
       (select count(*) from apps where status = 'pending')         as pending_now,
       (select round((percentile_cont(0.5) within group (
                 order by extract(epoch from (a.decided_at - a.created_at)) / 3600.0))::numeric, 1)
          from apps a cross join params
         where a.status in ('approved', 'declined')
           and (a.decided_at at time zone 'Africa/Lagos')::date
               between params.from_day and params.to_day)           as median_hours_to_decide,
       (select count(*) from ups)                                   as tracks_uploaded,
       (select count(distinct artist_id) from ups)                  as artists_uploading,
       (select count(*) from approved_in_range)                     as approved_in_range_artists,
       (select count(*) from approved_in_range r
         where exists (select 1 from public.tracks t where t.artist_id = r.user_id))
                                                                    as approved_who_uploaded;


-- =============================================================================
-- 9. AMBIENT TAP RATE
-- The music band on Matches. Same definitions as docs/queries/ambient-tap-rate.sql,
-- for a Lagos date range instead of "the last N days", admins excluded.
--   ambient_plays    band plays (source = 'ambient'), each past the 30 second rule
--   taps             artist-name taps from the band (at most one per member, per
--                    track, per Lagos day)
--   tap_rate         taps / ambient_plays. Can pass 1: a tap can come before the
--                    30 second mark that logs the play.
--   openers_who_tapped  of the members who opened Matches in the range, the share
--                    who tapped at least one artist name
-- This is the gate for any future paid placement (docs/DECISIONS.md, ambient item
-- 3). There is no threshold until there is beta data.
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
plays as (
  select tp.user_id
    from public.track_plays tp
    join public.profiles p on p.id = tp.user_id
   cross join params
   where tp.source = 'ambient'
     and not p.is_admin
     and (tp.played_at at time zone 'Africa/Lagos')::date
         between params.from_day and params.to_day
),
taps as (
  select t.user_id
    from public.ambient_taps t
    join public.profiles p on p.id = t.user_id
   cross join params
   where not p.is_admin
     and t.tap_day between params.from_day and params.to_day
),
openers as (
  select distinct e.user_id
    from public.app_events e
    join public.profiles p on p.id = e.user_id
   cross join params
   where e.name = 'matches_opened'
     and not p.is_admin
     and e.event_day between params.from_day and params.to_day
)
select (select count(*) from plays)                         as ambient_plays,
       (select count(distinct user_id) from plays)          as distinct_listeners,
       (select count(*) from taps)                          as taps,
       (select count(distinct user_id) from taps)           as distinct_tappers,
       round((select count(*) from taps)::numeric
             / nullif((select count(*) from plays), 0), 4)  as tap_rate,
       (select count(*) from openers)                       as matches_openers,
       round(100.0 * (select count(*) from openers o
                       where exists (select 1 from taps t where t.user_id = o.user_id))
             / nullif((select count(*) from openers), 0), 1) as pct_openers_who_tapped;


-- =============================================================================
-- 10. REPORTS: FILED, AND TIME TO THE FIRST ACTION
-- reports (0030). One row per reporter per item. A report is "closed" when a
-- manager dismissed or actioned it; the queue works by ITEM and closes every open
-- report on it together, so closed_at is the moment of the first action on the
-- item. Time to first action = closed_at - created_at, for reports FILED in the
-- range and closed by the time you run this. Reports still open are counted and
-- their oldest age is shown, because leaving them out of an average would flatter it.
-- Reports filed by admins are left out. Reports whose reporter deleted their account
-- (reporter_id is null, 0036) are kept: they are still reports.
-- =============================================================================
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
),
filed as (
  select r.*
    from public.reports r
    left join public.profiles p on p.id = r.reporter_id
   cross join params
   where (p.id is null or not p.is_admin)
     and (r.created_at at time zone 'Africa/Lagos')::date
         between params.from_day and params.to_day
)
select count(*)                                                        as reports_filed,
       count(*) filter (where item_type = 'person')                    as about_people,
       count(*) filter (where item_type = 'track')                     as about_tracks,
       count(*) filter (where status = 'actioned')                     as actioned,
       count(*) filter (where status = 'dismissed')                    as dismissed,
       count(*) filter (where status = 'open')                         as still_open,
       round((percentile_cont(0.5) within group (
              order by extract(epoch from (closed_at - created_at)) / 3600.0
            ) filter (where status <> 'open'))::numeric, 1)            as median_hours_to_first_action,
       round((percentile_cont(0.9) within group (
              order by extract(epoch from (closed_at - created_at)) / 3600.0
            ) filter (where status <> 'open'))::numeric, 1)            as p90_hours_to_first_action,
       round((max(extract(epoch from (now() - created_at)) / 3600.0)
              filter (where status = 'open'))::numeric, 1)             as oldest_open_hours
  from filed;

-- 10b. The same reports by reason, so a pattern shows (counts only).
with params as (
  select date '2026-12-01' as from_day,   -- <<< CHANGE THIS
         date '2026-12-14' as to_day      -- <<< CHANGE THIS
)
select r.item_type, r.reason, count(*) as reports
  from public.reports r
  left join public.profiles p on p.id = r.reporter_id
 cross join params
 where (p.id is null or not p.is_admin)
   and (r.created_at at time zone 'Africa/Lagos')::date
       between params.from_day and params.to_day
 group by r.item_type, r.reason
 order by reports desc;
