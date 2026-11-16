-- M6: the weekly chart, and the events that let the beta measure retention.
--
-- Decided 2026-11-15 after the staleness audit of the M6 entry against 0028 to
-- 0030 and the design screens; the rulings are in docs/DECISIONS.md under "M6
-- CHART AND EVENTS". Two unrelated needs share this file, as 0028 did, and for
-- the same reason: both have to exist before the screens that use them.
--
-- ---------------------------------------------------------------------------
-- 1. EVENTS COME FIRST BECAUSE THEY CANNOT BE BACKFILLED
--
-- Retention is something the beta has to MEASURE (docs/DECISIONS.md, line 6),
-- and three of the things it needs were recorded nowhere: that somebody came
-- back on a day, that they opened Matches, and that they tapped out to a
-- matched person's WhatsApp or Instagram. Anything not logged from the first
-- outside member's first day is lost for good.
--
-- app_events is one insert-only table written by ONE function, log_app_event(),
-- over a CLOSED set of three names:
--
--   active_day       the member opened the app. At most one per Lagos day.
--   matches_opened   the member opened Matches. At most one per Lagos day.
--   handle_tapped    the member tapped out to a handle. The detail is the
--                    PLATFORM, 'whatsapp' or 'instagram', and nothing else.
--                    At most one per platform per Lagos day.
--
-- An event NEVER stores another person's id, and that is structural rather than
-- a promise: the only id in the row is the actor's own, the detail is a CHECK
-- over two words so it cannot carry anything else, and the function accepts no
-- id of any kind. A handle tap says "this member tapped WhatsApp today", not who
-- was behind the handle.
--
-- "At most one per day" is a departure from a literal reading of the rulings,
-- which asked for it only of active_day. It is applied to all three because the
-- questions the beta asks are "did they, on day N", not "how many times", and
-- because an unbounded insert from a browser is a log anybody can fill: this
-- way a member can write at most four rows a day, the same bound ambient_taps
-- has. If a count is ever wanted it is one dropped index away.
--
-- The table has NO client grants and RLS with no policies, like track_plays and
-- ambient_taps. The only way in is the function; the only way out is the SQL
-- editor. It cascades with the member, so deleting an account deletes the log.
--
-- ---------------------------------------------------------------------------
-- 2. THE CHART
--
-- The chart is the last COMPLETED Africa/Lagos week (Monday 00:00 to Sunday
-- 24:00), with movement against the week before it, ranked among the tracks the
-- VIEWER may see. There is no snapshot table: both weeks are computed from
-- track_plays when asked, which is cheap at the size of a campus and means a
-- chart cannot drift from the data under it.
--
-- What counts, per track, in a window:
--
--   * plays with source = 'feed'. Ambient plays are excluded (DECISIONS, ambient
--     item 2); the band on /matches must never rank an artist.
--   * not the artist's own plays. record_play() has never refused them and the
--     player has no guard, so this is the only place they are kept out.
--   * not plays by a SUSPENDED member. Blocked listeners stay: a block is a
--     private relationship between two people and says nothing about whether
--     the listening happened.
--   * only tracks that are 'published' now, so a takedown or a removal drops the
--     track from every week it appeared in.
--   * only tracks whose artist is not hidden from the viewer
--     (private.is_hidden_from_me: a blocked pair, or a suspended artist). The
--     filter runs BEFORE ranking. Ranking first and hiding afterwards would
--     leave a gap in the numbers, and a gap is a visible shape for somebody who
--     is not supposed to exist, which breaks the silence a block promises.
--
-- Order, as ruled: distinct listeners, then plays, then saves made in the
-- window, then the earlier-published track (tracks.created_at, which is when it
-- was published), and finally the track id, which only exists so that two tracks
-- that are identical in every way still come out in the same order every time.
-- Saves by the artist themselves are not counted, for the reason their plays are
-- not: it would let an artist break their own ties. That is a small departure
-- from the rulings, which named saves without qualification.
--
-- The chart shows the top 20. A track that was on the week before but is not in
-- this chart is simply gone from it; a track that is in this chart and was not
-- on the week before is "New", but ONLY when the week before had a chart at all,
-- so the very first chart is not a column of "New".
--
-- Nothing here returns a person's id, a listener count or a play count: the
-- chart returns rank, track id and movement, and the app reads the track itself
-- through the normal tracks read, whose policies already apply the same hiding.
-- Doing it that way keeps ONE definition of what a viewer may see.
--
-- chart_week() answers the two things the screen needs besides the rows: which
-- week it is showing, and whether a chart exists yet. "Ready" means a deliberate
-- play was logged before the current week began, which is the ruling "before
-- the first week completes, the first chart drops Monday". It is one global
-- boolean and reveals nothing about anybody.
--
-- ---------------------------------------------------------------------------
-- 3. my_track_stats() STOPS COUNTING THE ARTIST'S OWN PLAYS
--
-- Replaced from 0028 with one condition added, so the number in Your studio and
-- the chart are built from the same plays. An artist who listens to their own
-- track will see their play count fall; that is the point, not a bug.
--
-- ---------------------------------------------------------------------------
-- No new error codes. Not a member, and not signed in, are P0031 as in every
-- other member-only function since 0027. An event the function does not know is
-- 22023, as check_rate_limit's bucket guard has been since 0003.
--
-- Wrapped in begin/commit, like 0028 to 0030, so a failure part-way leaves none
-- of it applied. Every statement is also idempotent (if not exists, or replace),
-- so a re-run is safe. If it errors mid-run, `rollback;` before anything else.
--
-- No 42P13 risk: the one replaced function, my_track_stats(), keeps its
-- signature and its return type.

begin;

-- ===========================================================================
-- app_events
-- ===========================================================================

-- event_day is the LAGOS date, for the reason ambient_taps.tap_day is: "one a
-- day" rolls over at midnight in Ile-Ife, not at 01:00 local time. It is a
-- column and not a range test on created_at because the unique index needs a
-- value to be unique on.
create table if not exists public.app_events (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  name text not null,
  detail text,
  event_day date not null default ((now() at time zone 'Africa/Lagos')::date),
  created_at timestamptz not null default now(),
  constraint app_events_name_known
    check (name in ('active_day', 'matches_opened', 'handle_tapped')),
  -- `detail is not null and ...` and not a bare IN: a CHECK passes on NULL, so
  -- `detail in (...)` alone would let a handle_tapped through with no platform.
  constraint app_events_detail_shape
    check (
      (name = 'handle_tapped'
        and detail is not null
        and detail in ('whatsapp', 'instagram'))
      or (name <> 'handle_tapped' and detail is null)
    )
);

comment on table public.app_events is
  'Retention events, one row per member per event per Lagos day. Insert-only through log_app_event(); no client grants. Never holds anybody else''s id: the only id is the actor''s, and detail is the platform for handle_tapped and null for everything else.';
comment on column public.app_events.detail is
  'whatsapp or instagram for handle_tapped, null for every other event. Closed by app_events_detail_shape; it cannot hold an identifier.';
comment on column public.app_events.event_day is
  'The Africa/Lagos calendar date of the event. Part of the uniqueness, so a repeat the same day is a no-op.';

-- One row per member, per event, per platform, per day. The detail is coalesced
-- because a unique index treats two NULLs as different, and active_day and
-- matches_opened have a null detail.
create unique index if not exists app_events_one_per_day
  on public.app_events (user_id, name, (coalesce(detail, '')), event_day);

-- Retention is read by day, so the day leads.
create index if not exists app_events_day_idx
  on public.app_events (event_day, name);

alter table public.app_events enable row level security;

revoke all on public.app_events from public;
revoke all on public.app_events from anon, authenticated;

-- ---------------------------------------------------------------------------
-- log_app_event()
--
-- Fire and forget from the app, like record_play() and log_ambient_tap(): a
-- refusal is for the logs and the tests, never for a member. `on conflict do
-- nothing` is the dedupe, so a repeat writes nothing and raises nothing.
--
-- The name and the detail are validated here AND by the table's CHECKs, which
-- is the lesson in docs/SECURITY.md about closed lists: a guard alone moves the
-- failure to the insert if somebody widens one and not the other, and a CHECK
-- alone gives the app an unhelpful error. Both say 22023 here.
-- ---------------------------------------------------------------------------
create or replace function public.log_app_event(
  p_name text,
  p_detail text default null
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  if p_name is null
     or p_name not in ('active_day', 'matches_opened', 'handle_tapped') then
    raise exception 'invalid_event'
      using errcode = '22023',
            hint = 'The name must be active_day, matches_opened or handle_tapped.';
  end if;

  if p_name = 'handle_tapped' then
    if p_detail is null or p_detail not in ('whatsapp', 'instagram') then
      raise exception 'invalid_event'
        using errcode = '22023',
              hint = 'handle_tapped takes whatsapp or instagram and nothing else.';
    end if;
  elsif p_detail is not null then
    raise exception 'invalid_event'
      using errcode = '22023',
            hint = 'Only handle_tapped takes a detail.';
  end if;

  insert into public.app_events (user_id, name, detail)
  values (v_uid, p_name, p_detail)
  on conflict do nothing;
end;
$$;

comment on function public.log_app_event(text, text) is
  'Records one retention event for the caller: active_day, matches_opened, or handle_tapped with the platform. At most one per day per name and platform; a repeat is silently ignored. Members only (P0031); an unknown event or a detail where none belongs is 22023. Accepts no id of any kind.';

revoke all on function public.log_app_event(text, text) from public;
revoke all on function public.log_app_event(text, text) from anon;
grant execute on function public.log_app_event(text, text) to authenticated;

-- ===========================================================================
-- my_track_stats(), replaced: plays exclude the artist's own
--
-- Copied from 0028 with ONE condition added to the plays subquery, which now
-- joins tracks to learn who made the track. The saves subquery, the left joins
-- and the access control (t.artist_id = auth.uid()) are untouched.
-- ===========================================================================
create or replace function public.my_track_stats()
returns table (
  track_id uuid,
  plays bigint,
  saves bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    t.id                                        as track_id,
    coalesce(p.play_count, 0)::bigint           as plays,
    coalesce(s.save_count, 0)::bigint           as saves
  from public.tracks t
  left join (
    select tp.track_id, count(*) as play_count
    from public.track_plays tp
    join public.tracks pt on pt.id = tp.track_id
    where tp.source <> 'ambient'
      and tp.user_id <> pt.artist_id
    group by tp.track_id
  ) p on p.track_id = t.id
  left join (
    select st.track_id, count(*) as save_count
    from public.saved_tracks st
    group by st.track_id
  ) s on s.track_id = t.id
  where t.artist_id = (select auth.uid());
$$;

comment on function public.my_track_stats() is
  'Play and save counts for the caller''s own tracks. One row per track, zeros included. Plays exclude ambient ones (0028) and the artist''s own (0031).';

revoke all on function public.my_track_stats() from public;
revoke all on function public.my_track_stats() from anon;
grant execute on function public.my_track_stats() to authenticated;

-- ===========================================================================
-- The chart
-- ===========================================================================

-- Both windows are range scans on played_at, and so is the 12-month delete in
-- docs/queries; the existing indexes lead with the track or the member.
create index if not exists track_plays_played_at_idx
  on public.track_plays (played_at);

-- ---------------------------------------------------------------------------
-- private.chart_ranks(): one window, ranked for the caller
--
-- [p_from, p_to): the start is inclusive and the end is not, so a play at
-- exactly Monday 00:00 belongs to the week it opens and to no other.
--
-- It takes the window as arguments so the filter exists ONCE for both weeks, and
-- so a test can ask about a window in a year nobody has played anything in.
-- It is in `private`, which the API does not expose, and has no grant: only the
-- SECURITY DEFINER functions below reach it. Hiding goes through
-- private.is_hidden_from_me(), which reads auth.uid() from the request and so
-- answers for the CALLER even though this runs as the owner.
--
-- row_number(), not rank(): the order is total (the track id is the last word),
-- so there are no shared places and "previous rank" is always one number.
-- ---------------------------------------------------------------------------
create or replace function private.chart_ranks(
  p_from timestamptz,
  p_to timestamptz
)
returns table (
  track_id uuid,
  rank integer
)
language sql
stable
security definer
set search_path = ''
as $$
  with listened as (
    select tp.track_id,
           count(distinct tp.user_id) as listeners,
           count(*)                   as plays
      from public.track_plays tp
      join public.tracks t on t.id = tp.track_id
      join public.profiles lp on lp.id = tp.user_id
     where tp.source = 'feed'
       and tp.played_at >= p_from
       and tp.played_at <  p_to
       and tp.user_id <> t.artist_id
       and lp.suspended_at is null
     group by tp.track_id
  ),
  saved as (
    select st.track_id, count(*) as saves
      from public.saved_tracks st
      join public.tracks t on t.id = st.track_id
     where st.created_at >= p_from
       and st.created_at <  p_to
       and st.user_id <> t.artist_id
     group by st.track_id
  ),
  visible as (
    select l.track_id,
           l.listeners,
           l.plays,
           coalesce(s.saves, 0) as saves,
           t.created_at
      from listened l
      join public.tracks t on t.id = l.track_id
      left join saved s on s.track_id = l.track_id
     where t.status = 'published'
       and not private.is_hidden_from_me(t.artist_id)
  )
  select v.track_id,
         (
           row_number() over (
             order by v.listeners desc,
                      v.plays desc,
                      v.saves desc,
                      v.created_at asc,
                      v.track_id asc
           )
         )::integer as rank
    from visible v
   order by 2;
$$;

revoke all on function private.chart_ranks(timestamptz, timestamptz) from public;
revoke all on function private.chart_ranks(timestamptz, timestamptz) from anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.chart_with_movement(): the chart for the week that ENDS at p_this_week
--
-- p_this_week is the start of the week that has not finished: the chart is the
-- seven days before it, and the week before that is the comparison.
--
-- is_new needs a prior chart to compare with. Without one, every track would be
-- "new" and the badge would say nothing, so it stays false and previous_rank
-- stays null for all of them.
-- ---------------------------------------------------------------------------
create or replace function private.chart_with_movement(p_this_week timestamptz)
returns table (
  rank integer,
  track_id uuid,
  previous_rank integer,
  is_new boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  with this_chart as (
    select r.track_id, r.rank
      from private.chart_ranks(p_this_week - interval '7 days', p_this_week) r
  ),
  before_chart as (
    select r.track_id, r.rank
      from private.chart_ranks(p_this_week - interval '14 days',
                               p_this_week - interval '7 days') r
  )
  select c.rank,
         c.track_id,
         b.rank as previous_rank,
         (exists (select 1 from before_chart) and b.track_id is null) as is_new
    from this_chart c
    left join before_chart b on b.track_id = c.track_id
   where c.rank <= 20
   order by c.rank;
$$;

revoke all on function private.chart_with_movement(timestamptz) from public;
revoke all on function private.chart_with_movement(timestamptz) from anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.chart_ready(): has a deliberate play been logged before p_before
--
-- Global, not per viewer: it answers "has any week finished with listening in
-- it", which is the same for everybody and says nothing about a person. The
-- argument is there so the "no" branch can be tested without emptying a table.
-- ---------------------------------------------------------------------------
create or replace function private.chart_ready(p_before timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.track_plays tp
     where tp.source = 'feed'
       and tp.played_at < p_before
  );
$$;

revoke all on function private.chart_ready(timestamptz) from public;
revoke all on function private.chart_ready(timestamptz) from anon, authenticated;

-- ---------------------------------------------------------------------------
-- weekly_chart()
--
-- The last completed Lagos week. date_trunc('week', ...) truncates to MONDAY,
-- and Africa/Lagos has no daylight saving, so "seven days earlier" is exactly
-- seven days and the Monday arithmetic cannot land on a short or long day.
--
-- #variable_conflict: the output columns are called rank and track_id, and so
-- are columns in the queries below. Every reference there is qualified, and the
-- directive makes a missed one read as the column rather than raise 42702.
-- ---------------------------------------------------------------------------
create or replace function public.weekly_chart()
returns table (
  rank integer,
  track_id uuid,
  previous_rank integer,
  is_new boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_this_week timestamptz;
begin
  if (select auth.uid()) is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  v_this_week := date_trunc('week', now() at time zone 'Africa/Lagos')
                   at time zone 'Africa/Lagos';

  return query
  select m.rank, m.track_id, m.previous_rank, m.is_new
    from private.chart_with_movement(v_this_week) m
   order by m.rank;
end;
$$;

comment on function public.weekly_chart() is
  'The chart for the last completed Africa/Lagos week (Monday 00:00 to Sunday 24:00), top 20, ranked among the tracks the caller may see, with the rank in the week before and whether the track is new. Distinct listeners, then plays, then saves, then earliest published. Excludes ambient plays, the artist''s own, and suspended listeners. Returns no person id and no count. Members only (P0031).';

revoke all on function public.weekly_chart() from public;
revoke all on function public.weekly_chart() from anon;
grant execute on function public.weekly_chart() to authenticated;

-- ---------------------------------------------------------------------------
-- chart_week(): which week the chart is, and whether there is one yet
--
-- week_start is that week's Monday and week_end its Sunday, as dates, which is
-- what the screen prints. ready is false until a week has finished with a
-- deliberate play in it: "The first chart drops Monday".
-- ---------------------------------------------------------------------------
create or replace function public.chart_week()
returns table (
  week_start date,
  week_end date,
  ready boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_this_week timestamptz;
  v_monday date;
begin
  if (select auth.uid()) is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  v_this_week := date_trunc('week', now() at time zone 'Africa/Lagos')
                   at time zone 'Africa/Lagos';
  v_monday := (v_this_week at time zone 'Africa/Lagos')::date;

  return query
  select v_monday - 7,
         v_monday - 1,
         private.chart_ready(v_this_week);
end;
$$;

comment on function public.chart_week() is
  'The week weekly_chart() describes, as dates (Monday and Sunday, Africa/Lagos), and whether a chart exists yet: false until a deliberate play was logged before the current week began. Members only (P0031).';

revoke all on function public.chart_week() from public;
revoke all on function public.chart_week() from anon;
grant execute on function public.chart_week() to authenticated;

commit;
