-- M3b: play telemetry.
--
-- track_plays is an append-only listening log. It is the only table in this
-- schema that no client can read at all: RLS is on, there are no policies, and
-- every privilege is revoked from anon and authenticated. The only two ways in
-- or out are the SECURITY DEFINER functions below.
--
-- That is deliberate. A raw play log is a behavioural record of who listened to
-- what and when; the product only ever needs counts, so only counts are
-- exposed. my_track_stats() returns aggregates for the caller's own tracks and
-- nothing else.
--
-- RETENTION: this table grows without bound. Before launch it needs a rule —
-- delete rows older than 12 months — scheduled with pg_cron or run by hand.
-- Not built here; noted in the README so it is not forgotten.

-- ---------------------------------------------------------------------------
-- track_plays
--
-- id is a bigint identity, not a uuid: this is a log nobody references by id,
-- and bigint keeps the index small. user_id has no default because no client
-- ever inserts here — record_play() supplies it from auth.uid().
-- ---------------------------------------------------------------------------
create table if not exists public.track_plays (
  id bigint generated always as identity primary key,
  user_id uuid not null
    references public.profiles (id) on delete cascade,
  track_id uuid not null
    references public.tracks (id) on delete cascade,
  played_at timestamptz not null default now()
);

comment on table public.track_plays is
  'Append-only listening log. No client grants; written only by record_play(), read only through my_track_stats(). Needs a 12-month retention rule before launch.';

-- Serves the 30-minute duplicate check: (who, what, when) newest first.
create index if not exists track_plays_recent_idx
  on public.track_plays (user_id, track_id, played_at desc);

-- Serves the per-track aggregation in my_track_stats().
create index if not exists track_plays_track_idx
  on public.track_plays (track_id);

-- ---------------------------------------------------------------------------
-- Row Level Security: on, with no policies, and no grants.
--
-- With RLS enabled and no policy, every read is denied even if a grant were
-- added later by mistake. The revokes below close the other door.
-- ---------------------------------------------------------------------------
alter table public.track_plays enable row level security;

revoke all on table public.track_plays from anon;
revoke all on table public.track_plays from authenticated;
revoke all on table public.track_plays from public;

-- ---------------------------------------------------------------------------
-- record_play()
--
-- Called by the client after 30 seconds of playback or at the end of the
-- track, whichever comes first. The client is not trusted to have actually
-- listened: the function's job is to bound the damage, not to verify it. What
-- it does guarantee:
--
--   * the caller is a member;
--   * the track is published right now;
--   * the same person cannot log the same track twice inside 30 minutes, so a
--     loop that replays a track all afternoon counts as a handful of plays
--     rather than thousands.
--
-- The advisory lock closes the race between the duplicate check and the
-- insert. Without it, two simultaneous calls both find no recent row and both
-- insert. The key is (user, track) with seed 3, so it cannot collide with the
-- save (1) or follow (2) locks.
-- ---------------------------------------------------------------------------
create or replace function public.record_play(p_track_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = 'P0001';
  end if;

  if not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0002';
  end if;

  if not exists (
    select 1
    from public.tracks t
    where t.id = p_track_id
      and t.status = 'published'
  ) then
    raise exception 'track_not_playable'
      using errcode = 'P0009',
            hint = 'Only published tracks can be counted.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(v_uid::text || ':' || p_track_id::text, 3)
  );

  if exists (
    select 1
    from public.track_plays p
    where p.user_id = v_uid
      and p.track_id = p_track_id
      and p.played_at > now() - interval '30 minutes'
  ) then
    -- Already counted recently. Silence is the correct answer: the client
    -- treats this as success, which it is.
    return;
  end if;

  insert into public.track_plays (user_id, track_id)
  values (v_uid, p_track_id);
end;
$$;

comment on function public.record_play(uuid) is
  'Logs one play for the caller. Members only, published tracks only, at most once per track per 30 minutes.';

revoke all on function public.record_play(uuid) from public;
revoke all on function public.record_play(uuid) from anon;
grant execute on function public.record_play(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- my_track_stats()
--
-- Counts for the caller's own tracks, and only those. Returns a row for every
-- track the caller has, including ones with no plays and no saves — a missing
-- row would read as a bug in the upload screen rather than as zero.
--
-- Aggregates are computed in subqueries and LEFT JOINed, so a track with 0
-- plays and 0 saves still appears once.
--
-- This is SECURITY DEFINER because track_plays has no client grants. The
-- WHERE clause is the whole access control: t.artist_id = auth.uid().
-- ---------------------------------------------------------------------------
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
  'Play and save counts for the caller''s own tracks. One row per track, zeros included.';

revoke all on function public.my_track_stats() from public;
revoke all on function public.my_track_stats() from anon;
grant execute on function public.my_track_stats() to authenticated;

-- ---------------------------------------------------------------------------
-- my_follower_count()
--
-- A count, never a list. Who follows whom is not exposed to anyone, including
-- the artist: the artist learns how many, not who.
-- ---------------------------------------------------------------------------
create or replace function public.my_follower_count()
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::bigint
  from public.artist_follows f
  where f.artist_id = (select auth.uid());
$$;

comment on function public.my_follower_count() is
  'How many members follow the caller. Count only — never the identities.';

revoke all on function public.my_follower_count() from public;
revoke all on function public.my_follower_count() from anon;
grant execute on function public.my_follower_count() to authenticated;
