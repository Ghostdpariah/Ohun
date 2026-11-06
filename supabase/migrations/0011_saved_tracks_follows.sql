-- M3b: saves and follows.
--
-- Two small join tables with the same shape and the same rules:
--
--   saved_tracks   a member's bookmarks, one row per (person, track)
--   artist_follows a member's subscriptions, one row per (person, artist)
--
-- Both default user_id to auth.uid() and grant INSERT on the *other* column
-- only. A client therefore cannot write a row on someone else's behalf even if
-- it tries: the column it would need to set is not in its grant, and the
-- default is the only thing that fills it. The policy then re-checks the same
-- thing, so a future grant mistake does not open a hole.
--
-- Every policy gates on public.is_member(), like every other table in this
-- schema apart from profiles.

-- ---------------------------------------------------------------------------
-- saved_tracks
-- ---------------------------------------------------------------------------
create table if not exists public.saved_tracks (
  user_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  track_id uuid not null
    references public.tracks (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, track_id)
);

comment on table public.saved_tracks is
  'A member''s saved tracks. One row per (person, track). Writable by that person only.';

-- The primary key covers "my saves" lookups; this one covers the cascade from
-- tracks and the per-track save count that my_track_stats() aggregates.
create index if not exists saved_tracks_track_idx
  on public.saved_tracks (track_id);

-- ---------------------------------------------------------------------------
-- Save limit: 500 per member
--
-- A trigger rather than a check in the client, for the same reason the
-- published-track limit is one: the rule belongs to the table, so it also holds
-- for a row inserted from the SQL editor.
--
-- The advisory lock is transaction-scoped and keyed on the user id, with seed 1
-- so it cannot collide with the track-limit trigger's seed 0. Without it two
-- simultaneous saves could both read 499 and both insert.
-- ---------------------------------------------------------------------------
create or replace function public.enforce_saved_track_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  saved_count int;
begin
  perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 1));

  select count(*)
    into saved_count
    from public.saved_tracks
   where user_id = new.user_id;

  if saved_count >= 500 then
    raise exception 'save_limit_reached'
      using errcode = 'P0011',
            hint = 'Remove a saved track before saving another.';
  end if;

  return new;
end;
$$;

revoke all on function public.enforce_saved_track_limit() from public;
revoke all on function public.enforce_saved_track_limit() from anon, authenticated;

drop trigger if exists saved_tracks_limit_trg on public.saved_tracks;
create trigger saved_tracks_limit_trg
  before insert on public.saved_tracks
  for each row
  execute function public.enforce_saved_track_limit();

-- ---------------------------------------------------------------------------
-- artist_follows
-- ---------------------------------------------------------------------------
create table if not exists public.artist_follows (
  user_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  artist_id uuid not null
    references public.artists (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, artist_id),

  -- Following yourself is not a feature. An artist's own row exists in
  -- public.artists, so the database has to say no explicitly.
  constraint artist_follows_not_self check (user_id <> artist_id)
);

comment on table public.artist_follows is
  'A member''s followed artists. One row per (person, artist). Writable by that person only.';

-- Covers the cascade from artists and my_follower_count()'s aggregation.
create index if not exists artist_follows_artist_idx
  on public.artist_follows (artist_id);

-- ---------------------------------------------------------------------------
-- Follow limit: 200 per member. Same construction as the save limit, seed 2.
-- ---------------------------------------------------------------------------
create or replace function public.enforce_follow_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  follow_count int;
begin
  perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 2));

  select count(*)
    into follow_count
    from public.artist_follows
   where user_id = new.user_id;

  if follow_count >= 200 then
    raise exception 'follow_limit_reached'
      using errcode = 'P0012',
            hint = 'Unfollow an artist before following another.';
  end if;

  return new;
end;
$$;

revoke all on function public.enforce_follow_limit() from public;
revoke all on function public.enforce_follow_limit() from anon, authenticated;

drop trigger if exists artist_follows_limit_trg on public.artist_follows;
create trigger artist_follows_limit_trg
  before insert on public.artist_follows
  for each row
  execute function public.enforce_follow_limit();

-- ---------------------------------------------------------------------------
-- Row Level Security
--
-- Read and delete are "own rows only". Insert re-checks the owner and, for
-- saves, that the track is still published — a saved track that has been taken
-- down should not be re-saveable.
-- ---------------------------------------------------------------------------
alter table public.saved_tracks enable row level security;
alter table public.artist_follows enable row level security;

drop policy if exists saved_tracks_select_own on public.saved_tracks;
create policy saved_tracks_select_own
  on public.saved_tracks
  for select
  to authenticated
  using (public.is_member() and user_id = (select auth.uid()));

drop policy if exists saved_tracks_insert_own on public.saved_tracks;
create policy saved_tracks_insert_own
  on public.saved_tracks
  for insert
  to authenticated
  with check (
    public.is_member()
    and user_id = (select auth.uid())
    -- The caller can read published tracks through tracks_select_published,
    -- so this subquery is evaluated with their own visibility.
    and exists (
      select 1
      from public.tracks t
      where t.id = track_id
        and t.status = 'published'
    )
  );

drop policy if exists saved_tracks_delete_own on public.saved_tracks;
create policy saved_tracks_delete_own
  on public.saved_tracks
  for delete
  to authenticated
  using (public.is_member() and user_id = (select auth.uid()));

drop policy if exists artist_follows_select_own on public.artist_follows;
create policy artist_follows_select_own
  on public.artist_follows
  for select
  to authenticated
  using (public.is_member() and user_id = (select auth.uid()));

drop policy if exists artist_follows_insert_own on public.artist_follows;
create policy artist_follows_insert_own
  on public.artist_follows
  for insert
  to authenticated
  with check (
    public.is_member()
    and user_id = (select auth.uid())
    -- Redundant with artist_follows_not_self, and kept anyway: a policy is
    -- where someone looks to answer "can I follow myself", and the answer
    -- should be visible there rather than three lines up in a table
    -- constraint.
    and user_id <> artist_id
  );

drop policy if exists artist_follows_delete_own on public.artist_follows;
create policy artist_follows_delete_own
  on public.artist_follows
  for delete
  to authenticated
  using (public.is_member() and user_id = (select auth.uid()));

-- No UPDATE policy on either table. A save is a save or it is nothing; there
-- is no column worth editing.

-- ---------------------------------------------------------------------------
-- Grants
--
-- Revoke before granting: 0004 stripped the blanket Supabase grants for new
-- objects, but revoking explicitly keeps this file readable on its own.
--
-- INSERT is granted on the non-owner column only. user_id is filled by its
-- default (auth.uid()); a client has no privilege to set it.
-- ---------------------------------------------------------------------------
revoke all on table public.saved_tracks from anon;
revoke all on table public.saved_tracks from authenticated;

grant select on public.saved_tracks to authenticated;
grant insert (track_id) on public.saved_tracks to authenticated;
grant delete on public.saved_tracks to authenticated;

revoke all on table public.artist_follows from anon;
revoke all on table public.artist_follows from authenticated;

grant select on public.artist_follows to authenticated;
grant insert (artist_id) on public.artist_follows to authenticated;
grant delete on public.artist_follows to authenticated;
