-- Two things: a rate limit on reports, and the beta numbers for the team.
--
-- WRITTEN 2026-11-27. NOT APPLIED. For review. Apply AFTER 0037 (it reproduces
-- check_rate_limit() and the signup_attempts CHECK from there, so an older copy of
-- either would drop oau_code and oau_email). Test 25 covers it.
--
-- ===========================================================================
-- 1. THE "report" BUCKET
-- ===========================================================================
-- 10 reports per member per hour, enforced by the APP before it calls file_report():
-- submitReport() asks check_rate_limit('report', <an HMAC of the member's id>, 10, 3600),
-- keyed exactly like oau_code (a digest only the server can compute, so nobody can name
-- another member's counter, and the id is never stored).
--
-- WHY. Every report emails every manager and admin who is switched on (up to 50
-- addresses, 0035). A member, or a script holding one member's session, could file
-- reports as fast as the app answers and use up the day's email quota, and the same
-- quota sends the sign-in emails, so people could no longer sign in.
--
-- "report" is added to the bucket list in BOTH places, as 0020 and 0037 did: the CHECK
-- on signup_attempts.bucket and the guard inside check_rate_limit(). A CHECK cannot be
-- widened in place, so it is looked up in the catalog, dropped and added again; the
-- function is reproduced from 0037 with exactly one change, the list.
--
-- The limiter fails OPEN for reports (the app logs and lets the report through if the
-- counter cannot answer): a safety report must never be lost to a broken counter. That
-- is the opposite of the verification limits, which fail closed.
--
-- ===========================================================================
-- 2. beta_numbers(p_from, p_to): THE NUMBERS, FOR MANAGERS AND ADMINS
-- ===========================================================================
-- ONE row of totals for a range of Lagos calendar days (both ends included). Every
-- column is a count, a rate or a median; none can carry an id, a name, an email or a
-- handle, and there is no per-person row anywhere in it. Managers and admins only
-- (is_manager() is true for an admin): anybody else gets manager_only (P0026). Dates
-- that are null, backwards or more than 730 days apart get invalid_range (P0076).
--
-- ADMINS AND MANAGERS ARE LEFT OUT OF EVERY COUNT: a profile with is_admin or
-- is_manager set is not a member for these purposes. A pair of members counts as a
-- mutual match only if BOTH are not staff; an action BY staff is never counted; a
-- member's own action about a staff member (a hi, a pass) is the member's and is.
--
-- It is built on docs/queries/beta-metrics.sql, and DIFFERS FROM IT in these ways:
--   * managers are excluded as well as admins (the file excluded only admins).
--   * day-1 and day-7 return come with their denominators (day1_eligible and
--     day7_eligible: members who joined in the range and are old enough for the
--     day to have passed). A count of returns with no denominator cannot be read.
--     Two columns the request did not list; they are the same query's other half.
--   * members_total is also an extra column: the denominator of the verified share.
--   * members_active_in_range is new (distinct members with an active_day event).
--   * says_hi and passes are new (hi and pass decisions BY members, in the range).
--   * mutuals_with_a_handle_tap is new and APPROXIMATE, because a handle tap records
--     only the platform and never whose handle (0031): it counts mutual pairs completed
--     in the range in which EITHER member tapped some handle on or after the day they
--     matched, inside the range. A member with several connections can make several
--     pairs count, and a tap can have been on another connection's handle.
--   * the file's "taps per mutual" ratio is not here: the UI shows taps and mutuals
--     and the reader divides.
--   * oau_verified is a count and oau_verified_pct is its share of members_total, both
--     as at the END of the range (the file did the same).
--   * ambient plays are counted by the Lagos date of the play, not "the last N days".
--   * activation, return, matches opened, mutual matches, applications, uploads and
--     reports use the file's definitions unchanged: activated is onboarded (a chosen
--     name and at least one intent) AND a first FEED play within 24 hours of joining,
--     the clock starting at the join because nothing records when onboarding finished;
--     a day-N return is an active_day event on exactly the join day plus N; reports
--     are those FILED in the range, closed or not at the time you ask, and the median
--     is closed_at minus created_at over the closed ones (the first action on the item).
--   * tracks_published counts tracks created in the range by artists who are not staff,
--     including any removed or taken down since.
--
-- THE SMALL-NUMBER CAVEAT, which the page says too: with a handful of members a total
-- of 1 is a person. The function cannot prevent that; it is why the page is for the
-- team only and why nothing here is per-person.
--
-- ERROR CODES. P0076 invalid_range is new (P0075 was the last, 0037). It reuses
-- manager_only (P0026).

begin;

-- ---------------------------------------------------------------------------
-- 1. The "report" bucket, widened with its CHECK (per 0020, 0033 and 0037)
-- ---------------------------------------------------------------------------
do $$
declare
  v_name text;
begin
  for v_name in
    select con.conname
      from pg_constraint con
      join pg_class rel on rel.oid = con.conrelid
      join pg_namespace nsp on nsp.oid = rel.relnamespace
     where nsp.nspname = 'public'
       and rel.relname = 'signup_attempts'
       and con.contype = 'c'
       and pg_get_constraintdef(con.oid) like '%bucket%'
  loop
    execute format(
      'alter table public.signup_attempts drop constraint %I',
      v_name
    );
  end loop;
end
$$;

alter table public.signup_attempts
  add constraint signup_attempts_bucket_known
  check (bucket in (
    'ip', 'email', 'join_ip', 'join_email', 'join_miss', 'song_search',
    'oau_code', 'oau_email',
    'report'
  ));

comment on column public.signup_attempts.bucket is
  'Which allowance this row counts. The list is closed on purpose: a free-text bucket would let a careless caller fragment counting and silently defeat the limit. Widened in 0020 (join page), 0033 (song search), 0037 (OAU code requests, per member and per student email) and 0038 (reports, per member); the guard in check_rate_limit() must list the same names.';

-- ---------------------------------------------------------------------------
-- The function
--
-- Reproduced in full from 0037, with ONE list changed: the bucket list in the
-- guard. Everything else (the signature, the pinned search_path, the digest
-- check, the window arithmetic, the upsert, the key-scoped cleanup, the return)
-- is as it was.
--
-- Original comment, unchanged:
--
-- The only entry point. Increments a counter and reports whether the caller is
-- still under the limit. Fixed windows (not sliding) keep this to one atomic
-- upsert.
--
-- `anon` must be able to execute it: the signup form and the join page run
-- before a session exists. A browser calling it directly can only exhaust its
-- own bucket: it cannot read, reset or enumerate counters. That holds for
-- song_search too, because the app keys it on a digest only the server can
-- compute, so nobody can name another member's counter.
-- ---------------------------------------------------------------------------
create or replace function public.check_rate_limit(
  p_bucket text,
  p_key_hash text,
  p_limit integer,
  p_window_seconds integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_window_start timestamptz;
  v_attempts integer;
begin
  -- The one changed list (0038 added report). Kept in step with
  -- signup_attempts_bucket_known above: the guard gives a caller a clear 22023 instead of a constraint
  -- violation naming a constraint they cannot see.
  if p_bucket not in (
    'ip', 'email', 'join_ip', 'join_email', 'join_miss', 'song_search',
    'oau_code', 'oau_email',
    'report'
  ) then
    raise exception 'invalid bucket' using errcode = '22023';
  end if;

  -- Only a hex HMAC digest is accepted. This is the contract that keeps raw
  -- addresses out of the table even if a caller is careless.
  if p_key_hash is null or p_key_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'expected a hex hmac-sha256 digest' using errcode = '22023';
  end if;

  if p_window_seconds is null or p_window_seconds < 1 then
    raise exception 'invalid window' using errcode = '22023';
  end if;

  v_window_start := to_timestamp(
    floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds
  );

  insert into public.signup_attempts (bucket, key_hash, window_start, attempts)
  values (p_bucket, p_key_hash, v_window_start, 1)
  on conflict (bucket, key_hash, window_start)
  do update set attempts = public.signup_attempts.attempts + 1
  returning attempts into v_attempts;

  -- Cleanup bounded to this key: it walks the primary-key prefix, never the
  -- whole table, so it costs nothing on a hot path.
  delete from public.signup_attempts
  where bucket = p_bucket
    and key_hash = p_key_hash
    and window_start < now() - interval '1 day';

  return v_attempts <= p_limit;
end;
$$;

-- Re-applied verbatim. create or replace preserves existing grants, so these
-- are belt and braces rather than strictly required.
revoke all on function public.check_rate_limit(text, text, integer, integer)
  from public;
grant execute on function public.check_rate_limit(text, text, integer, integer)
  to anon, authenticated;


-- ---------------------------------------------------------------------------
-- 2. beta_numbers()
--
-- SECURITY DEFINER because every table it reads has no client grant. One
-- statement, one row. Names in the CTEs are prefixed or distinct from the output
-- columns, which plpgsql treats as variables.
-- ---------------------------------------------------------------------------
create or replace function public.beta_numbers(p_from date, p_to date)
returns table (
  joins bigint,
  activated bigint,
  day1_eligible bigint,
  day1_return bigint,
  day7_eligible bigint,
  day7_return bigint,
  members_active_in_range bigint,
  matches_opened bigint,
  says_hi bigint,
  passes bigint,
  mutual_matches bigint,
  handle_taps_whatsapp bigint,
  handle_taps_instagram bigint,
  mutuals_with_a_handle_tap bigint,
  feed_plays bigint,
  ambient_plays bigint,
  ambient_taps bigint,
  ambient_tap_rate numeric,
  members_total bigint,
  oau_verified bigint,
  oau_verified_pct numeric,
  artist_applications bigint,
  artists_approved bigint,
  tracks_published bigint,
  reports_filed bigint,
  reports_closed bigint,
  median_hours_to_first_action numeric
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  if p_from is null
     or p_to is null
     or p_from > p_to
     or p_to - p_from > 730 then
    raise exception 'invalid_range' using errcode = 'P0076';
  end if;

  return query
  with members as (
    -- Everybody who is not an admin or a manager. Nothing below reads profiles again.
    select p.id,
           p.created_at,
           p.display_name_set,
           p.intents,
           p.oau_verified_at,
           (p.created_at at time zone 'Africa/Lagos')::date as join_day
      from public.profiles p
     where not p.is_admin
       and not p.is_manager
  ),
  cohort as (
    select m.*
      from members m
     where m.join_day between p_from and p_to
  ),
  today as (
    select (now() at time zone 'Africa/Lagos')::date as d
  ),
  mutual as (
    -- Both said hi, each once, counted once per pair on the day the second hi was
    -- said. Both people must be members.
    select a.viewer_id as u1,
           a.candidate_id as u2,
           (greatest(a.created_at, b.created_at) at time zone 'Africa/Lagos')::date as done_day
      from public.match_decisions a
      join public.match_decisions b
        on b.viewer_id = a.candidate_id
       and b.candidate_id = a.viewer_id
       and b.decision = 'hi'
      join members ma on ma.id = a.viewer_id
      join members mb on mb.id = a.candidate_id
     where a.decision = 'hi'
       and a.viewer_id < a.candidate_id
  ),
  mutual_in as (
    select mu.*
      from mutual mu
     where mu.done_day between p_from and p_to
  ),
  plays as (
    select tp.source
      from public.track_plays tp
      join members m on m.id = tp.user_id
     where (tp.played_at at time zone 'Africa/Lagos')::date between p_from and p_to
  ),
  ev as (
    select e.user_id, e.name, e.detail, e.event_day
      from public.app_events e
      join members m on m.id = e.user_id
     where e.event_day between p_from and p_to
  ),
  decided as (
    select d.decision
      from public.match_decisions d
      join members m on m.id = d.viewer_id
     where (d.created_at at time zone 'Africa/Lagos')::date between p_from and p_to
  ),
  filed as (
    -- Reports filed in the range by a member, or by somebody whose account is gone
    -- (reporter_id is null). A report filed by an admin or a manager is not counted.
    select r.created_at, r.closed_at, r.status
      from public.reports r
      left join members m on m.id = r.reporter_id
     where (r.reporter_id is null or m.id is not null)
       and (r.created_at at time zone 'Africa/Lagos')::date between p_from and p_to
  ),
  agg as (
    select
      (select count(*) from cohort) as a_joins,

      -- Onboarded (a chosen name and at least one intent) AND a first FEED play within
      -- 24 hours of joining.
      (select count(*)
         from cohort c
        where c.display_name_set
          and cardinality(c.intents) > 0
          and exists (
            select 1
              from public.track_plays tp
             where tp.user_id = c.id
               and tp.source = 'feed'
               and tp.played_at >= c.created_at
               and tp.played_at <  c.created_at + interval '24 hours'
          )) as a_activated,

      -- Day-N return: an active_day event on exactly join day + N, for members old
      -- enough that the day has passed. The event may fall after the range.
      (select count(*) from cohort c cross join today t where c.join_day + 1 <= t.d)
        as a_day1_eligible,
      (select count(*)
         from cohort c cross join today t
        where c.join_day + 1 <= t.d
          and exists (
            select 1 from public.app_events e
             where e.user_id = c.id
               and e.name = 'active_day'
               and e.event_day = c.join_day + 1
          )) as a_day1_return,
      (select count(*) from cohort c cross join today t where c.join_day + 7 <= t.d)
        as a_day7_eligible,
      (select count(*)
         from cohort c cross join today t
        where c.join_day + 7 <= t.d
          and exists (
            select 1 from public.app_events e
             where e.user_id = c.id
               and e.name = 'active_day'
               and e.event_day = c.join_day + 7
          )) as a_day7_return,

      (select count(distinct v.user_id) from ev v where v.name = 'active_day')
        as a_active,
      (select count(distinct v.user_id) from ev v where v.name = 'matches_opened')
        as a_opened,

      (select count(*) from decided d where d.decision = 'hi') as a_hi,
      (select count(*) from decided d where d.decision = 'pass') as a_pass,
      (select count(*) from mutual_in) as a_mutual,

      (select count(*) from ev v where v.name = 'handle_tapped' and v.detail = 'whatsapp')
        as a_tap_wa,
      (select count(*) from ev v where v.name = 'handle_tapped' and v.detail = 'instagram')
        as a_tap_ig,
      -- APPROXIMATE (see the header): either member tapped some handle on or after the
      -- day they matched, inside the range.
      (select count(*)
         from mutual_in mi
        where exists (
          select 1 from ev v
           where v.name = 'handle_tapped'
             and v.user_id in (mi.u1, mi.u2)
             and v.event_day >= mi.done_day
        )) as a_mutual_tapped,

      (select count(*) from plays pl where pl.source = 'feed') as a_feed_plays,
      (select count(*) from plays pl where pl.source = 'ambient') as a_ambient_plays,
      (select count(*)
         from public.ambient_taps t
         join members m on m.id = t.user_id
        where t.tap_day between p_from and p_to) as a_ambient_taps,

      -- As at the end of the range.
      (select count(*) from members m where m.join_day <= p_to) as a_members_total,
      (select count(*)
         from members m
        where m.join_day <= p_to
          and m.oau_verified_at is not null
          and (m.oau_verified_at at time zone 'Africa/Lagos')::date <= p_to) as a_verified,

      (select count(*)
         from public.artist_applications aa
         join members m on m.id = aa.user_id
        where (aa.created_at at time zone 'Africa/Lagos')::date between p_from and p_to)
        as a_applications,
      (select count(*)
         from public.artist_applications aa
         join members m on m.id = aa.user_id
        where aa.status = 'approved'
          and (aa.decided_at at time zone 'Africa/Lagos')::date between p_from and p_to)
        as a_approved,
      (select count(*)
         from public.tracks t
         join members m on m.id = t.artist_id
        where (t.created_at at time zone 'Africa/Lagos')::date between p_from and p_to)
        as a_tracks,

      (select count(*) from filed) as a_reports,
      (select count(*) from filed f where f.status <> 'open') as a_reports_closed,
      (select round((percentile_cont(0.5) within group (
                order by extract(epoch from (f.closed_at - f.created_at)) / 3600.0
              ))::numeric, 1)
         from filed f
        where f.status <> 'open') as a_median_hours
  )
  select
    a.a_joins,
    a.a_activated,
    a.a_day1_eligible,
    a.a_day1_return,
    a.a_day7_eligible,
    a.a_day7_return,
    a.a_active,
    a.a_opened,
    a.a_hi,
    a.a_pass,
    a.a_mutual,
    a.a_tap_wa,
    a.a_tap_ig,
    a.a_mutual_tapped,
    a.a_feed_plays,
    a.a_ambient_plays,
    a.a_ambient_taps,
    case when a.a_ambient_plays > 0
         then round(a.a_ambient_taps::numeric / a.a_ambient_plays, 4)
    end,
    a.a_members_total,
    a.a_verified,
    round(100.0 * a.a_verified / nullif(a.a_members_total, 0), 1),
    a.a_applications,
    a.a_approved,
    a.a_tracks,
    a.a_reports,
    a.a_reports_closed,
    a.a_median_hours
    from agg a;
end;
$$;

comment on function public.beta_numbers(date, date) is
  'Managers and admins only (manager_only P0026; null, backwards or over-730-day dates invalid_range P0076). ONE row of totals for a range of Lagos days, both ends included, with admins and managers left out of every count. Counts, rates and a median only: no id, name, email or handle, and no per-person row. Definitions are in the header of 0038 and docs/queries/beta-metrics.sql.';

revoke all on function public.beta_numbers(date, date) from public;
revoke all on function public.beta_numbers(date, date) from anon;
grant execute on function public.beta_numbers(date, date) to authenticated;

commit;
