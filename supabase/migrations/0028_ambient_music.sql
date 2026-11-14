-- M4 app layer, database half: the ambient music band and the detail behind a
-- match card.
--
-- Two unrelated needs share this file because both had to exist before the
-- matches screen could be built, and both came out of the staleness audit of
-- 0027 against the design screens and the code. The decisions are recorded in
-- docs/DECISIONS.md under Matching: "AMBIENT MUSIC" and "APP-LAYER RULINGS".
--
-- ---------------------------------------------------------------------------
-- 1. AMBIENT PLAYS MUST BE TOLD APART FROM DELIBERATE ONES
--
-- track_plays gains a `source`: 'feed' (every row that exists today) or
-- 'ambient'. Nothing could tell them apart before, because record_play() takes
-- no source and the client reports a play after 30 seconds of playback, which
-- an auto-playing band reaches without the member touching anything.
--
-- Four existing readers would otherwise count ambient plays, and all four are
-- replaced here with the filter added and nothing else changed:
--
--   * my_track_stats()  an artist's own play counts
--   * my_member_link()  the "active" count -- a joiner who played a track in
--   * my_artist_link()  their first seven days -- which feeds the referral
--   * list_links()      numbers and the ranking of links on /admin/links
--
-- Without the filter a new member who merely OPENS /matches becomes "active"
-- and a link's ranking measures how many people opened a screen.
--
-- There is no chart function to filter: the chart is M6 and unbuilt. When it
-- lands it must read `source <> 'ambient'` as well (docs/ROADMAP.md, M6).
--
-- record_play()'s 30-minute dedupe is scoped to source = 'feed'. That is not
-- tidiness. Unscoped, an ambient play of a track would suppress a DELIBERATE
-- play of the same track for half an hour, which undercounts real listening.
-- The new record_ambient_play() dedupes within 'ambient' only, so the two never
-- suppress each other.
--
-- ---------------------------------------------------------------------------
-- 2. TAP MEASUREMENT
--
-- ambient_taps records that a member opened an artist from the ambient band:
-- one row per user, per track, per Lagos day. Tap rate = taps / ambient plays
-- (docs/queries/ambient-tap-rate.sql), and that rate is the gate for any future
-- paid placement. No threshold is set until beta data exists.
--
-- The table is insert-only and has NO client grants. log_ambient_tap() is the
-- only way in.
--
-- Known and accepted: a member can call log_ambient_tap() for a track they
-- never heard and inflate their own tap. The cost is one row per track per
-- day per member, the rate is read per artist across many members, and the
-- figure is a gate on a feature that does not exist yet. Gating the call on a
-- prior ambient play would be wrong in the other direction: a member taps the
-- artist name within seconds, before the 30-second play threshold has logged.
--
-- ---------------------------------------------------------------------------
-- 3. WHAT A MATCH CARD NEEDS THAT 0027 DOES NOT RETURN
--
-- my_matches() is unchanged. It returns ONE photo path and one reason string,
-- and the card and the expanded card draw more. match_detail(p_offer_id)
-- returns it: the candidate's photos set to Everyone in slot order, the
-- artists both people follow, the pinned songs both people share, and the
-- genres both people picked.
--
-- It never returns the candidate's id. Two things in its output deserve
-- saying anyway:
--
--   * photo_paths carry the candidate's uuid INSIDE each path, because
--     profile_photos.path is generated from it (0022). That is the leak
--     already accepted in docs/SECURITY.md, and no other field in the output
--     carries it.
--   * shared_artists carry artist ids, which are public by design: the artist
--     page is /artists/<id> and the feed already carries them.
--
-- A pinned song has no campus track id, because mainstream songs are metadata
-- only. Its identifier here is the Apple source id, null for a manual pin, and
-- the key is named source_id so nothing mistakes it for a tracks.id.
--
-- ---------------------------------------------------------------------------
-- Error codes: ONE new code, P0049 ambient_track_unavailable. Reused as they
-- stand: P0031 not_a_member, P0047 offer_not_found, P0048 already_decided,
-- P0009 track_not_playable (the code record_play() already raises). P0010,
-- P0037 and P0005 stay retired. Never P0004.
--
-- THIS FILE IS WRAPPED IN begin/commit. It adds a column, replaces five
-- functions, creates a table and four functions; a failure part-way through
-- would leave track_plays with a source column that record_play() ignores, or
-- the "active" count half-filtered. If it errors mid-run, `rollback;` before
-- anything else.
--
-- No 42P13 risk: every replaced function keeps its signature and its return
-- type. Only bodies change.
-- ---------------------------------------------------------------------------

begin;

-- ---------------------------------------------------------------------------
-- track_plays.source
--
-- NOT NULL with a default, so every existing row becomes 'feed' without a
-- separate update. The allowlist is a CHECK rather than an enum: adding a value
-- later is one constraint swap instead of an ALTER TYPE, and the closed list
-- appears in every function below that reads it, so widening it should be
-- noticed (docs/SECURITY.md: a closed list is usually closed in more than one
-- place).
-- ---------------------------------------------------------------------------
alter table public.track_plays
  add column if not exists source text not null default 'feed';

alter table public.track_plays
  drop constraint if exists track_plays_source_known;

alter table public.track_plays
  add constraint track_plays_source_known
  check (source in ('feed', 'ambient'));

comment on column public.track_plays.source is
  'feed = a deliberate play from the feed, a queue or Now Playing; ambient = the band on the matches screen. Ambient plays are excluded from my_track_stats(), the referral "active" count and the future chart.';

-- ---------------------------------------------------------------------------
-- record_play(), replaced: the dedupe is scoped to source = 'feed'
--
-- Same signature, same return type, same codes. The only changes are the
-- `p.source = 'feed'` in the dedupe and the explicit source on the insert.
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
      and p.source = 'feed'
      and p.played_at > now() - interval '30 minutes'
  ) then
    -- Already counted recently. Silence is the correct answer: the client
    -- treats this as success, which it is.
    return;
  end if;

  insert into public.track_plays (user_id, track_id, source)
  values (v_uid, p_track_id, 'feed');
end;
$$;

comment on function public.record_play(uuid) is
  'Logs one deliberate (feed) play for the caller. Members only, published tracks only, at most once per track per 30 minutes within source = feed. Ambient plays go through record_ambient_play().';

revoke all on function public.record_play(uuid) from public;
revoke all on function public.record_play(uuid) from anon;
grant execute on function public.record_play(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- record_ambient_play()
--
-- The ambient twin of record_play(): the same member and published-track
-- checks, the same 30-minute dedupe, but within source = 'ambient' only. The
-- 30-SECOND listening rule lives in the player, not here, exactly as it does
-- for the feed.
--
-- The advisory lock key carries ':ambient' so an ambient report and a feed
-- report for the same track do not serialise against each other.
--
-- P0031 for a non-member, deliberately not record_play()'s P0002: every new
-- function in this migration uses the one not_a_member code. P0009 is reused
-- for an unpublished track because the client already treats it as ignorable.
-- ---------------------------------------------------------------------------
create or replace function public.record_ambient_play(p_track_id uuid)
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
    hashtextextended(v_uid::text || ':' || p_track_id::text || ':ambient', 3)
  );

  if exists (
    select 1
    from public.track_plays p
    where p.user_id = v_uid
      and p.track_id = p_track_id
      and p.source = 'ambient'
      and p.played_at > now() - interval '30 minutes'
  ) then
    return;
  end if;

  insert into public.track_plays (user_id, track_id, source)
  values (v_uid, p_track_id, 'ambient');
end;
$$;

comment on function public.record_ambient_play(uuid) is
  'Logs one ambient (matches-screen band) play for the caller. Members only, published tracks only, at most once per track per 30 minutes within source = ambient. Never counted by my_track_stats() or the referral active count.';

revoke all on function public.record_ambient_play(uuid) from public;
revoke all on function public.record_ambient_play(uuid) from anon;
grant execute on function public.record_ambient_play(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- my_track_stats(), replaced: plays exclude ambient
--
-- Copied from 0012 with ONE change, `where tp.source <> 'ambient'` inside the
-- plays subquery. The saves subquery, the left joins and the access control
-- (t.artist_id = auth.uid()) are untouched.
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
    where tp.source <> 'ambient'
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
  'Play and save counts for the caller''s own tracks. One row per track, zeros included. Plays exclude ambient ones (0028).';

revoke all on function public.my_track_stats() from public;
revoke all on function public.my_track_stats() from anon;
grant execute on function public.my_track_stats() to authenticated;

-- ---------------------------------------------------------------------------
-- my_member_link(), my_artist_link() and list_links(), replaced
--
-- Copied from 0018. The ONLY change in each is `and tp.source <> 'ambient'`
-- inside the "active" exists-subquery, so "active" now means: joined through
-- the link and made at least one DELIBERATE play in the first seven days.
-- Everything else -- columns, order, limits, the manager gate, the comments --
-- is as it was.
-- ---------------------------------------------------------------------------
create or replace function public.my_member_link()
returns table (
  slug text,
  joins integer,
  active_7d integer,
  max_joins integer,
  active boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.slug,
         (select count(*)::integer
            from public.profiles p
           where p.referred_by_link = l.id),
         (select count(*)::integer
            from public.profiles p
           where p.referred_by_link = l.id
             and exists (
               select 1
                 from public.track_plays tp
                where tp.user_id = p.id
                  and tp.source <> 'ambient'
                  and tp.played_at >= p.created_at
                  and tp.played_at <= p.created_at + interval '7 days'
             )),
         l.max_joins,
         l.active
    from public.referral_links l
   where l.owner_id = (select auth.uid())
     and l.kind = 'member'
   limit 1;
$$;

comment on function public.my_member_link() is
  'The caller''s member link and its counts. Never returns who joined. "Active" excludes ambient plays (0028).';

revoke all on function public.my_member_link() from public;
revoke all on function public.my_member_link() from anon;
grant execute on function public.my_member_link() to authenticated;

create or replace function public.my_artist_link()
returns table (
  slug text,
  joins integer,
  active_7d integer,
  max_joins integer,
  active boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.slug,
         (select count(*)::integer
            from public.profiles p
           where p.referred_by_link = l.id),
         (select count(*)::integer
            from public.profiles p
           where p.referred_by_link = l.id
             and exists (
               select 1
                 from public.track_plays tp
                where tp.user_id = p.id
                  and tp.source <> 'ambient'
                  and tp.played_at >= p.created_at
                  and tp.played_at <= p.created_at + interval '7 days'
             )),
         l.max_joins,
         l.active
    from public.referral_links l
   where l.owner_id = (select auth.uid())
     and l.kind = 'artist'
   limit 1;
$$;

comment on function public.my_artist_link() is
  'The caller''s artist link and its counts, for the studio card. "Active" excludes ambient plays (0028).';

revoke all on function public.my_artist_link() from public;
revoke all on function public.my_artist_link() from anon;
grant execute on function public.my_artist_link() to authenticated;

create or replace function public.list_links(p_kind text default null)
returns table (
  id uuid,
  slug text,
  kind text,
  label text,
  joins integer,
  active_7d integer,
  max_joins integer,
  active boolean,
  updated_at timestamptz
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

  return query
    select t.id, t.slug, t.kind, t.label, t.joins, t.active_7d, t.max_joins,
           t.active, t.updated_at
      from (
        select l.id,
               l.slug,
               l.kind,
               l.label,
               l.max_joins,
               l.active,
               l.created_at,
               l.updated_at,
               (select count(*)::integer
                  from public.profiles p
                 where p.referred_by_link = l.id) as joins,
               (select count(*)::integer
                  from public.profiles p
                 where p.referred_by_link = l.id
                   and exists (
                     select 1
                       from public.track_plays tp
                      where tp.user_id = p.id
                        and tp.source <> 'ambient'
                        and tp.played_at >= p.created_at
                        and tp.played_at <= p.created_at + interval '7 days'
                   )) as active_7d
          from public.referral_links l
         where p_kind is null or l.kind = p_kind
      ) t
     order by t.active_7d desc, t.created_at desc
     limit 200;
end;
$$;

comment on function public.list_links(text) is
  'Managers only. Up to 200 links with counts and last-changed time, newest first among equals. Never returns who joined, who owns a link, or who changed it. "Active" excludes ambient plays (0028).';

revoke all on function public.list_links(text) from public;
revoke all on function public.list_links(text) from anon;
grant execute on function public.list_links(text) to authenticated;

-- ---------------------------------------------------------------------------
-- ambient_taps
--
-- tap_day is the LAGOS date, so "one per user, per track, per day" rolls over
-- at midnight in Ile-Ife rather than at 01:00 local time, the same reasoning
-- as lagos_day_start() (0017). It is a plain date rather than a range test on
-- created_at because the unique constraint needs a value to be unique on.
--
-- Cascades from profiles and tracks, so deleting a member or a track leaves no
-- orphaned tap. RLS is on and there are no policies and no grants: the only
-- way in is log_ambient_tap() below, and the only way out is the SQL editor.
-- ---------------------------------------------------------------------------
create table if not exists public.ambient_taps (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  track_id uuid not null references public.tracks (id) on delete cascade,
  tap_day date not null default ((now() at time zone 'Africa/Lagos')::date),
  created_at timestamptz not null default now(),
  constraint ambient_taps_one_per_day unique (user_id, track_id, tap_day)
);

comment on table public.ambient_taps is
  'One row per member, per track, per Lagos day: somebody opened an artist from the ambient band. Insert-only, no client grants. Tap rate = taps / ambient plays; see docs/queries/ambient-tap-rate.sql.';
comment on column public.ambient_taps.tap_day is
  'The Africa/Lagos calendar date of the tap. Part of the uniqueness, so a second tap on the same track the same day is a no-op.';

-- The tap-rate query reads by track and by time.
create index if not exists ambient_taps_track_idx
  on public.ambient_taps (track_id, created_at);

alter table public.ambient_taps enable row level security;

revoke all on public.ambient_taps from public;
revoke all on public.ambient_taps from anon, authenticated;

-- ---------------------------------------------------------------------------
-- log_ambient_tap()
--
-- Fire and forget from the app: it never blocks navigation to the artist page,
-- so a refusal here is for the logs and the tests, not for a member.
--
-- `on conflict do nothing` is the dedupe. A second tap on the same track on the
-- same Lagos day writes nothing and raises nothing.
--
-- An unknown or unpublished track is P0049, a code of its own because the
-- failure is different from record_ambient_play()'s: that one refuses to COUNT
-- a play, this one refuses to record interest in something that is not there.
-- ---------------------------------------------------------------------------
create or replace function public.log_ambient_tap(p_track_id uuid)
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

  if not exists (
    select 1
    from public.tracks t
    where t.id = p_track_id
      and t.status = 'published'
  ) then
    raise exception 'ambient_track_unavailable'
      using errcode = 'P0049',
            hint = 'That track does not exist or is no longer published.';
  end if;

  insert into public.ambient_taps (user_id, track_id, tap_day)
  values (v_uid, p_track_id, (now() at time zone 'Africa/Lagos')::date)
  on conflict do nothing;
end;
$$;

comment on function public.log_ambient_tap(uuid) is
  'Records that the caller opened an artist from the ambient band. At most one row per track per Lagos day; a repeat is silently ignored. Unknown or unpublished track raises P0049.';

revoke all on function public.log_ambient_tap(uuid) from public;
revoke all on function public.log_ambient_tap(uuid) from anon;
grant execute on function public.log_ambient_tap(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- ambient_queue()
--
-- One queue per matching session, about 20 tracks. Half from the viewer's taste
-- (tracks by artists they follow, and tracks in a genre they picked), half
-- random published tracks, shuffled together.
--
--   * NEVER the viewer's own tracks.
--   * Published tracks only.
--   * Fewer than 20 eligible: all of them, shuffled.
--   * Fewer than 10 taste matches: the shortfall is filled from the random
--     pool, so the queue is still 20 long rather than short.
--   * Never the same artist twice in a row WHEN THAT IS POSSIBLE. It is not
--     possible when one artist has more than half of the queue, and then the
--     repeat is unavoidable rather than a bug.
--
-- The ordering is a random shuffle, then a repair pass. At each step it takes
-- the first track in shuffled order whose artist is not the one just played --
-- UNLESS some other artist has so many left that skipping them now would leave
-- a repeat unavoidable later, in which case it takes that artist's track
-- first. That is the exact condition for the rest of the queue to remain
-- arrangeable, so the pass never paints itself into a corner that a different
-- choice would have avoided, and it stays random in every other case.
--
-- What it returns is what the player needs and nothing more. artist_id is here
-- because the band links to the artist page, and an artist id is public by
-- design. audio_path is NEVER returned: audio is signed per track by
-- /api/play/[id], and the cover paths are signed by the server like the
-- feed's.
--
-- VOLATILE because of random().
-- ---------------------------------------------------------------------------
create or replace function public.ambient_queue()
returns table (
  queue_position integer,
  track_id uuid,
  title text,
  genre text,
  artist_id uuid,
  artist_name text,
  cover_path text,
  cover_thumb_path text,
  created_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  c_size constant integer := 20;
  c_taste constant integer := 10;
  v_me uuid;
  v_genres text[];
  v_eligible integer;
  v_taste uuid[];
  v_rest uuid[];
  v_chosen uuid[];
  v_pool_ids uuid[];
  v_pool_artists uuid[];
  v_out uuid[] := '{}';
  v_last uuid := null;
  v_n integer;
  v_pick integer;
  v_top uuid;
  v_top_n integer;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  select p.genres
    into v_genres
    from public.profiles p
   where p.id = v_me;

  select count(*)::integer
    into v_eligible
    from public.tracks t
   where t.status = 'published'
     and t.artist_id <> v_me;

  if v_eligible <= c_size then
    v_chosen := array(
      select t.id
        from public.tracks t
       where t.status = 'published'
         and t.artist_id <> v_me
    );
  else
    v_taste := array(
      select t.id
        from public.tracks t
       where t.status = 'published'
         and t.artist_id <> v_me
         and (
           t.artist_id in (
             select af.artist_id
               from public.artist_follows af
              where af.user_id = v_me
           )
           or t.genre = any(v_genres)
         )
       order by random()
       limit c_taste
    );

    v_rest := array(
      select t.id
        from public.tracks t
       where t.status = 'published'
         and t.artist_id <> v_me
         and not (t.id = any(v_taste))
       order by random()
       limit c_size - cardinality(v_taste)
    );

    v_chosen := v_taste || v_rest;
  end if;

  -- Shuffle the chosen tracks. The two arrays stay parallel because both are
  -- ordered by the same random key, computed once per row.
  select array_agg(x.id order by x.r),
         array_agg(x.artist_id order by x.r)
    into v_pool_ids, v_pool_artists
    from (
      select t.id, t.artist_id, random() as r
        from public.tracks t
       where t.id = any(v_chosen)
    ) x;

  v_n := coalesce(cardinality(v_pool_ids), 0);

  while v_n > 0 loop
    -- The artist with the most tracks left, other than the one just played.
    select u.a, count(*)::integer
      into v_top, v_top_n
      from unnest(v_pool_artists) as u(a)
     where u.a is distinct from v_last
     group by u.a
     order by count(*) desc, u.a
     limit 1;

    v_pick := null;

    if v_top is not null and v_top_n > ceil((v_n - 1) / 2.0) then
      -- Skipping this artist now would force a repeat later. Take theirs.
      for i in 1..v_n loop
        if v_pool_artists[i] = v_top then
          v_pick := i;
          exit;
        end if;
      end loop;
    else
      for i in 1..v_n loop
        if v_pool_artists[i] is distinct from v_last then
          v_pick := i;
          exit;
        end if;
      end loop;
    end if;

    -- Nothing left but the artist just played: the repeat is unavoidable.
    if v_pick is null then
      v_pick := 1;
    end if;

    v_out := v_out || v_pool_ids[v_pick];
    v_last := v_pool_artists[v_pick];
    v_pool_ids := v_pool_ids[1:v_pick - 1] || v_pool_ids[v_pick + 1:v_n];
    v_pool_artists :=
      v_pool_artists[1:v_pick - 1] || v_pool_artists[v_pick + 1:v_n];
    v_n := v_n - 1;
  end loop;

  return query
  select u.pos::integer,
         t.id,
         t.title,
         t.genre,
         t.artist_id,
         a.artist_name,
         t.cover_path,
         t.cover_thumb_path,
         t.created_at
    from unnest(v_out) with ordinality as u(id, pos)
    join public.tracks t on t.id = u.id
    join public.artists a on a.id = t.artist_id
   order by u.pos;
end;
$$;

comment on function public.ambient_queue() is
  'About 20 published tracks for the matches-screen band: half from the caller''s taste, half random, shuffled, never the caller''s own, never the same artist twice in a row when avoidable. Returns artist_id (public) and never audio_path.';

revoke all on function public.ambient_queue() from public;
revoke all on function public.ambient_queue() from anon;
grant execute on function public.ambient_queue() to authenticated;

-- ---------------------------------------------------------------------------
-- match_detail()
--
-- Everything the card and the expanded card draw beyond what my_matches()
-- returns. See the notes at the top of this file for what it deliberately does
-- not return and the one accepted leak inside photo_paths.
--
-- The checks run in the order decide_match() runs them, so the same offer id
-- gets the same answer from both: an offer that is not the caller's, or does
-- not exist, is P0047 either way (and the two cases are indistinguishable, so
-- nothing is learned about which ids exist); a decided offer is P0048.
--
-- STABLE: it reads and writes nothing.
--
-- shared_artists
--   [{ "artist_id": uuid, "name": text, "photo_path": text|null }, ...]
--   photo_path is artist_photo_path(), so it is null when the artist's slot 1
--   is not visible to the caller. Ordered by name.
-- shared_songs
--   [{ "source_id": text|null, "title": text, "artist_name": text }, ...]
--   The key is the same one my_matches() scores on: the Apple source id when
--   there is one, a normalised title and artist for a hand-typed pin. The
--   title and artist shown are the CANDIDATE'S own wording.
-- ---------------------------------------------------------------------------
create or replace function public.match_detail(p_offer_id uuid)
returns table (
  photo_paths text[],
  shared_artists jsonb,
  shared_songs jsonb,
  shared_genres text[]
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_candidate uuid;
  v_my_genres text[];
  v_cand_genres text[];
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  select mo.candidate_id
    into v_candidate
    from public.match_offers mo
   where mo.id = p_offer_id
     and mo.viewer_id = v_me;

  if v_candidate is null then
    raise exception 'offer_not_found'
      using errcode = 'P0047',
            hint = 'That card is no longer in your stack. Reload.';
  end if;

  if exists (
    select 1
      from public.match_decisions md
     where md.viewer_id = v_me
       and md.candidate_id = v_candidate
  ) then
    raise exception 'already_decided'
      using errcode = 'P0048',
            hint = 'A pass and a say-hi are both final.';
  end if;

  select p.genres into v_my_genres
    from public.profiles p
   where p.id = v_me;

  select p.genres into v_cand_genres
    from public.profiles p
   where p.id = v_candidate;

  return query
  select
    array(
      select pp.path
        from public.profile_photos pp
       where pp.user_id = v_candidate
         and pp.visibility = 'everyone'
       order by pp.position
    ),
    coalesce(
      (
        select jsonb_agg(
                 jsonb_build_object(
                   'artist_id', s.artist_id,
                   'name', s.artist_name,
                   'photo_path', s.photo_path
                 )
                 order by s.artist_name, s.artist_id
               )
          from (
            select a.id as artist_id,
                   a.artist_name,
                   public.artist_photo_path(a.id) as photo_path
              from public.artist_follows cf
              join public.artist_follows mf on mf.artist_id = cf.artist_id
              join public.artists a on a.id = cf.artist_id
             where cf.user_id = v_candidate
               and mf.user_id = v_me
          ) s
      ),
      '[]'::jsonb
    ),
    coalesce(
      (
        select jsonb_agg(
                 jsonb_build_object(
                   'source_id', ps.source_id,
                   'title', ps.title,
                   'artist_name', ps.artist
                 )
                 order by ps.position
               )
          from public.pinned_songs ps
         where ps.user_id = v_candidate
           and (
             case
               when ps.source_id is not null
                 then ps.source || ':' || ps.source_id
               else lower(btrim(ps.title)) || '|' || lower(btrim(ps.artist))
             end
           ) in (
             select case
                      when ms.source_id is not null
                        then ms.source || ':' || ms.source_id
                      else lower(btrim(ms.title)) || '|' || lower(btrim(ms.artist))
                    end
               from public.pinned_songs ms
              where ms.user_id = v_me
           )
      ),
      '[]'::jsonb
    ),
    array(
      select g
        from unnest(v_cand_genres) g
       where g = any(v_my_genres)
       order by g
    );
end;
$$;

comment on function public.match_detail(uuid) is
  'The photos (Everyone only, slot order) and the shared artists, songs and genres behind one of the caller''s match offers. Never returns the candidate''s id; the photo paths carry it inside the path (accepted, docs/SECURITY.md). Not the caller''s offer or no such offer: P0047. Already decided: P0048.';

revoke all on function public.match_detail(uuid) from public;
revoke all on function public.match_detail(uuid) from anon;
grant execute on function public.match_detail(uuid) to authenticated;

commit;
