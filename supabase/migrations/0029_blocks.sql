-- M5, landing 1: blocks, and every place a block has to filter.
--
-- The rulings are in docs/DECISIONS.md under "Safety (M5)". This file is
-- DATABASE ONLY. It changes no app code, and a block cannot be CREATED from the
-- app until the screens exist, but every filter below is live the moment this
-- is applied, and the feed, artist pages and playback follow it through the
-- tracks and artists policies without an app change.
--
-- ---------------------------------------------------------------------------
-- WHAT A BLOCK IS
--
-- Either person can block. It is SILENT: the blocked person is never told, and
-- nothing a client can call lets them find out (see "THE ORACLE" below).
--
-- It is SYMMETRIC, for everyone, artists included. A blocked pair does not see
-- each other anywhere, in either direction: not in stacks, not in connections,
-- not in photos, not in the feed, not on artist pages, not in the ambient band,
-- not in plays. When a member blocks an artist the artist's music disappears
-- for that member, and when an artist blocks a member the member loses the
-- artist's page and tracks.
--
-- A block deletes the follows between the two, in both directions. Saves stay,
-- and are filtered: a saved track by somebody you blocked is not shown, and
-- comes back with an unblock.
--
-- BLOCKS ARE HISTORY. Unblocking sets unblocked_at and never deletes the row.
-- Re-blocking adds a new row, so a pair's whole history stays. An ACTIVE block
-- (unblocked_at is null) filters everything. A pair that has EVER had a block
-- is treated as a severed connection that never returns: see "EVER".
--
-- ---------------------------------------------------------------------------
-- EVER, AND WHY IT REACHES FOUR PLACES, NOT ONE
--
-- The ruling says my_connections() excludes any pair that has ever had a block.
-- A connection is nothing but two mutual 'hi' rows in match_decisions, and
-- three things read those rows, so all three have to agree or the rule leaks:
--
--   * my_connections()   the list, and the handles in it
--   * decide_match()     whether a hello is "mutual", which is what hands the
--                        other person's handles back
--   * can_view_photo()   whether a matches-only photo is visible to a "match"
--
-- Excluding the pair from the first only would leave the other two free to
-- reveal a handle or a photo to somebody the member had cut off, the moment
-- they unblocked.
--
-- The fourth is my_matches(), and it was added on review. A pair that was
-- unblocked and never decided would otherwise reappear in each other's stack,
-- where every swipe is pointless: decide_match() will never make them mutual.
-- It is filtered both when the stack is BUILT and on every READ of it, because
-- an offer cached before the block and still cached after the unblock is the
-- exact case that slips through a build-time filter.
--
-- All four use private.ever_blocked_pair().
--
-- ---------------------------------------------------------------------------
-- THE ORACLE, AND THE private SCHEMA
--
-- Every function in the public schema is an endpoint any signed-in member can
-- call with the public anon key. A helper in public that answers "is X hidden
-- from me" would let anybody ask, for any id they know, "has this person
-- blocked me?" -- which is exactly what a silent block exists to prevent, and
-- an artist's id is public by design, so it would be easy to ask.
--
-- The helpers therefore live in a schema called private, which the API does
-- not expose. authenticated is granted USAGE on the schema and EXECUTE on the
-- two helpers the row-level-security POLICIES call, because a policy runs with
-- the caller's own privileges. The two helpers that only definer functions call
-- have no grant at all.
--
-- THIS ASSUMES `private` IS NOT IN THE PROJECT'S "Exposed schemas" SETTING,
-- which is the default (only public and graphql_public are). The apply steps
-- include a query to confirm it. If it ever is exposed, these helpers become
-- the oracle described above.
--
-- Every filter calls ONE helper, private.is_hidden_from_me(), rather than the
-- blocks table. That is deliberate: suspension (0030) hides a member from
-- everyone by redefining that one function, and no call site below changes.
--
-- ---------------------------------------------------------------------------
-- WHAT THIS DOES NOT TOUCH
--
-- Cover images are in a PUBLIC bucket and signed audio links last an hour, so
-- a URL already issued survives a block until it expires (docs/SECURITY.md,
-- accepted for the beta). The cached match_offers rows are not deleted on a
-- block: they are filtered on read, which is the one mechanism, so there is
-- nothing to keep in step.
--
-- ---------------------------------------------------------------------------
-- Error codes: P0050 block_target_not_found, P0051 cannot_block_self,
-- P0052 block_not_found. A source outside the allowed three raises 22023 rather
-- than a code, as check_rate_limit's bucket guard does. Reused as they stand:
-- P0031 not_a_member, P0047 offer_not_found, P0049, P0009. P0005, P0010 and
-- P0037 stay retired and P0053 is the next free code. Never P0004.
--
-- THIS FILE IS WRAPPED IN begin/commit. It creates a schema, a table, four
-- helpers and three functions, replaces ten functions and four policies. A
-- failure part-way would leave a policy calling a helper that does not exist,
-- and every read of tracks or artists would then fail. If it errors mid-run,
-- `rollback;` before anything else.
--
-- No 42P13 risk: every replaced function keeps its signature and return type.
-- ---------------------------------------------------------------------------

begin;

-- ---------------------------------------------------------------------------
-- The private schema
-- ---------------------------------------------------------------------------
create schema if not exists private;

revoke all on schema private from public;
grant usage on schema private to authenticated;

-- ---------------------------------------------------------------------------
-- blocks
--
-- `id` is the durable handle a client gets back and later passes to
-- unblock_member(): a row id, never a person's. blocker_id and blocked_id are
-- never returned by anything.
--
-- One ACTIVE block per directed pair, by the partial unique index. History is
-- unbounded: the same pair can be blocked, unblocked and blocked again, and each
-- is its own row. A mutual block is two rows, one each way, and unblocking one
-- leaves the other filtering.
--
-- on delete cascade is for a deleted PROFILE only. Nothing in the app deletes a
-- block row, and nothing is granted that could.
-- ---------------------------------------------------------------------------
create table if not exists public.blocks (
  id uuid primary key default gen_random_uuid(),
  blocker_id uuid not null references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  unblocked_at timestamptz,
  constraint blocks_not_self check (blocker_id <> blocked_id),
  constraint blocks_unblock_after_block
    check (unblocked_at is null or unblocked_at >= created_at)
);

comment on table public.blocks is
  'History of blocks. Never deleted: unblocking sets unblocked_at. An active block (unblocked_at is null) hides the pair from each other everywhere, in both directions; a pair that has EVER had a block is a severed connection and never returns. No client grants: block_member(), unblock_member() and my_blocks() are the only doors.';
comment on column public.blocks.id is
  'The handle a client holds and passes to unblock_member(). Never a person id.';
comment on column public.blocks.unblocked_at is
  'Null while the block is active. Set once, by the blocker, and never cleared: a new block is a new row.';

create unique index if not exists blocks_one_active_per_pair
  on public.blocks (blocker_id, blocked_id)
  where unblocked_at is null;

-- Both directions, ever or active: ever_blocked_pair() and is_blocked_pair()
-- each look a pair up both ways round.
create index if not exists blocks_pair_idx
  on public.blocks (blocker_id, blocked_id);

create index if not exists blocks_reverse_idx
  on public.blocks (blocked_id, blocker_id);

alter table public.blocks enable row level security;

revoke all on public.blocks from public;
revoke all on public.blocks from anon, authenticated;

-- ---------------------------------------------------------------------------
-- The helpers, all in private
-- ---------------------------------------------------------------------------

-- Is there an ACTIVE block between these two, in either direction.
create or replace function private.is_blocked_pair(p_a uuid, p_b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.blocks b
     where b.unblocked_at is null
       and (
         (b.blocker_id = p_a and b.blocked_id = p_b)
         or (b.blocker_id = p_b and b.blocked_id = p_a)
       )
  );
$$;

-- Has there EVER been a block between these two, active or not.
create or replace function private.ever_blocked_pair(p_a uuid, p_b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.blocks b
     where (b.blocker_id = p_a and b.blocked_id = p_b)
        or (b.blocker_id = p_b and b.blocked_id = p_a)
  );
$$;

-- THE helper every filter calls: is this member hidden from the CALLER.
--
-- From the caller's side only, because everything it guards is "what can I
-- see". Never true for the caller themselves, and false for a null subject, so
-- it can sit in a where clause over a nullable column without surprising
-- anybody. A suspended member is added HERE in 0030 and nowhere else.
create or replace function private.is_hidden_from_me(p_subject uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_subject is not null
     and p_subject is distinct from (select auth.uid())
     and private.is_blocked_pair((select auth.uid()), p_subject);
$$;

-- The same question about the maker of a track, for the saved_tracks policy:
-- tracks read as the CALLER are already filtered by RLS, so a hidden track
-- cannot be looked up through the table. This reads it as the owner.
create or replace function private.track_hidden_from_me(p_track_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select private.is_hidden_from_me(t.artist_id)
        from public.tracks t
       where t.id = p_track_id
    ),
    false
  );
$$;

revoke all on function private.is_blocked_pair(uuid, uuid) from public;
revoke all on function private.is_blocked_pair(uuid, uuid) from anon;
revoke all on function private.ever_blocked_pair(uuid, uuid) from public;
revoke all on function private.ever_blocked_pair(uuid, uuid) from anon;
revoke all on function private.is_hidden_from_me(uuid) from public;
revoke all on function private.is_hidden_from_me(uuid) from anon;
revoke all on function private.track_hidden_from_me(uuid) from public;
revoke all on function private.track_hidden_from_me(uuid) from anon;

-- ONLY the two the policies call. A policy runs with the caller's privileges, so
-- it needs EXECUTE. The other two are reached only from SECURITY DEFINER
-- functions, which run as the owner, and so have no grant to authenticated at
-- all: calling either one directly is refused.
grant execute on function private.is_hidden_from_me(uuid) to authenticated;
grant execute on function private.track_hidden_from_me(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- block_member()
--
-- One door for three entry points, because each of the three has a different
-- HANDLE and none of them is a person id:
--
--   'offer'       the expanded match card: match_offers.id, the caller's own
--   'connection'  a Connections row: match_decisions.id, the caller's own hi
--   'artist'      an artist page: the artist id, which is public by design
--
-- Every miss is the same P0050, whichever kind: an offer that is not yours, a
-- connection that is not yours and an id that is not an artist look identical.
--
-- Returns the block id. Idempotent: blocking somebody already blocked returns
-- the existing active block and changes nothing, so a double tap raises nothing
-- and a retry is safe.
--
-- What a block does, in one transaction: records the block, and deletes the
-- follows between the two in both directions. It deletes nothing else: saves
-- and match_decisions stay, and the filters hide them.
--
-- The advisory lock serialises two simultaneous blocks of the same pair, so the
-- partial unique index never has to be what rejects the second.
-- ---------------------------------------------------------------------------
create or replace function public.block_member(p_source text, p_ref uuid)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_target uuid;
  v_block uuid;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  -- A closed set, checked before anything is read or written.
  if p_source is null or p_source not in ('offer', 'connection', 'artist') then
    raise exception 'invalid_block_source'
      using errcode = '22023',
            hint = 'p_source must be offer, connection or artist.';
  end if;

  v_target := case p_source
    when 'offer' then (
      select mo.candidate_id
        from public.match_offers mo
       where mo.id = p_ref
         and mo.viewer_id = v_me
    )
    when 'connection' then (
      select md.candidate_id
        from public.match_decisions md
       where md.id = p_ref
         and md.viewer_id = v_me
         and md.decision = 'hi'
    )
    when 'artist' then (
      select a.id
        from public.artists a
       where a.id = p_ref
    )
  end;

  if v_target is null then
    raise exception 'block_target_not_found'
      using errcode = 'P0050';
  end if;

  if v_target = v_me then
    raise exception 'cannot_block_self'
      using errcode = 'P0051';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(v_me::text || ':' || v_target::text, 5)
  );

  select b.id
    into v_block
    from public.blocks b
   where b.blocker_id = v_me
     and b.blocked_id = v_target
     and b.unblocked_at is null;

  if v_block is null then
    insert into public.blocks (blocker_id, blocked_id)
    values (v_me, v_target)
    returning id into v_block;
  end if;

  -- Both directions. Following is one-way and only ever aimed at an artist, so
  -- for a member and an artist this removes at most one row, and for two
  -- artists at most two. Run on every call, including a repeat, which is
  -- harmless and means a half-finished earlier attempt is finished.
  delete from public.artist_follows af
   where (af.user_id = v_me and af.artist_id = v_target)
      or (af.user_id = v_target and af.artist_id = v_me);

  return v_block;
end;
$$;

comment on function public.block_member(text, uuid) is
  'Blocks somebody, silently, from an offer, a connection or an artist page. Symmetric: the pair is hidden from each other everywhere. Deletes the follows between them in both directions and nothing else. Idempotent. Returns the block id, never a person id. Unknown target P0050, self P0051, bad source 22023.';

revoke all on function public.block_member(text, uuid) from public;
revoke all on function public.block_member(text, uuid) from anon;
grant execute on function public.block_member(text, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- unblock_member()
--
-- Sets unblocked_at on the CALLER's own active block and never deletes
-- anything. Only the person who blocked can lift it: a block somebody else made
-- is not visible here, and its id is the same P0052 as one that never existed.
--
-- What it does not do: restore the follows the block deleted, or bring back a
-- connection. A pair that has ever had a block stays severed (see EVER above);
-- an unblock only lifts the hiding.
-- ---------------------------------------------------------------------------
create or replace function public.unblock_member(p_block_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  update public.blocks b
     set unblocked_at = now()
   where b.id = p_block_id
     and b.blocker_id = v_me
     and b.unblocked_at is null;

  if not found then
    raise exception 'block_not_found'
      using errcode = 'P0052';
  end if;
end;
$$;

comment on function public.unblock_member(uuid) is
  'Lifts the caller''s own active block by setting unblocked_at. Never deletes, never restores follows or a connection. Not yours, already lifted or no such block: P0052.';

revoke all on function public.unblock_member(uuid) from public;
revoke all on function public.unblock_member(uuid) from anon;
grant execute on function public.unblock_member(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- my_blocks()
--
-- For Settings: the caller's own ACTIVE blocks, to see and undo them. It lists
-- only blocks the caller MADE. A block somebody made of the caller is never
-- listed, here or anywhere, which is what keeps it silent.
--
-- No photo: a blocked person's photo is refused by can_view_photo() by design,
-- so the row shows an initial. A name that was derived from an email address is
-- never shown (docs/DECISIONS.md), so it reads as "A member".
-- ---------------------------------------------------------------------------
create or replace function public.my_blocks()
returns table (
  block_id uuid,
  display_name text,
  blocked_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  return query
  select b.id,
         case when p.display_name_set then p.display_name else 'A member' end,
         b.created_at
    from public.blocks b
    join public.profiles p on p.id = b.blocked_id
   where b.blocker_id = v_me
     and b.unblocked_at is null
   order by b.created_at desc;
end;
$$;

comment on function public.my_blocks() is
  'The caller''s own active blocks, newest first, for Settings. Only blocks the caller made; a block made of the caller is never listed. Returns block ids and names, never person ids.';

revoke all on function public.my_blocks() from public;
revoke all on function public.my_blocks() from anon;
grant execute on function public.my_blocks() to authenticated;

-- ---------------------------------------------------------------------------
-- The ten replaced functions
--
-- Each is the applied version with the M5 lines ADDED and nothing else
-- changed; every added line carries an M5 comment. Generated from 0018, 0027
-- and 0028 rather than retyped, so nothing drifted in the copy.
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- can_view_photo(), replaced
-- ---------------------------------------------------------------------------
create or replace function public.can_view_photo(p_path text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_photo uuid;
  v_first text;
  v_second text;
  v_me uuid;
begin
  if not public.is_member() then
    return false;
  end if;

  if p_path is null then
    return false;
  end if;

  v_me := (select auth.uid());
  v_first := split_part(p_path, '/', 1);

  -- An anchored strip, not replace(): replace would remove '.webp' from
  -- anywhere in the string, so a deliberately odd name could be massaged into
  -- something that parses. Only a trailing extension comes off.
  v_second := regexp_replace(split_part(p_path, '/', 2), '\.webp$', '');

  -- Both casts are guarded. A malformed name must read as "no"; an error
  -- raised inside a policy is not a refusal, it fails the whole statement.
  if v_first !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
    return false;
  end if;

  v_owner := v_first::uuid;

  -- M5. A blocked pair never sees each other's photos, in either direction.
  --
  -- This sits BEFORE the owner branch and before any match branch, as
  -- docs/DECISIONS.md requires: a pair that is blocked but still has mutual
  -- 'hi' rows must not keep seeing each other through the matches branch below.
  -- It cannot hide anybody's photo from themselves, because a member is never
  -- hidden from themselves (private.is_hidden_from_me).
  --
  -- It is also the single place suspension (0030) will land for photos: the
  -- helper is redefined there, and this call does not change.
  if private.is_hidden_from_me(v_owner) then
    return false;
  end if;

  if v_me = v_owner then
    return true;
  end if;

  if v_second !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
    return false;
  end if;

  v_photo := v_second::uuid;

  return exists (
    select 1
      from public.profile_photos pp
     where pp.id = v_photo
       and pp.user_id = v_owner
       and (
         pp.visibility = 'everyone'
         or (
           pp.visibility = 'matches'
           -- "Matched" means a mutual hi AND no block, ever. A pair that has
           -- ever had a block is a severed connection, and a severed
           -- connection never comes back, even after an unblock: otherwise a
           -- matches-only photo would reappear to somebody the member had cut
           -- off. docs/DECISIONS.md, M5 ruling 2.
           and not private.ever_blocked_pair(v_me, v_owner)
           and exists (
             select 1
               from public.match_decisions mine
              where mine.viewer_id = v_me
                and mine.candidate_id = v_owner
                and mine.decision = 'hi'
           )
           and exists (
             select 1
               from public.match_decisions theirs
              where theirs.viewer_id = v_owner
                and theirs.candidate_id = v_me
                and theirs.decision = 'hi'
           )
         )
       )
  );
end;
$$;

comment on function public.can_view_photo(text) is
  'Whether the caller may see the object at p_path. Members only; never for a blocked pair, in either direction (0029); the owner for anything in their own folder; everybody else where the row says everyone, or where it says matches AND the two have exchanged a mutual hi and have never had a block. M5 adds suspension in the helper, not here.';

revoke all on function public.can_view_photo(text) from public;
revoke all on function public.can_view_photo(text) from anon;
grant execute on function public.can_view_photo(text) to authenticated;

-- ---------------------------------------------------------------------------
-- my_matches(), replaced
-- ---------------------------------------------------------------------------
create or replace function public.my_matches()
returns table (
  offer_id uuid,
  rank integer,
  display_name text,
  photo_path text,
  reason text,
  genres text[],
  intents text[]
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_my_genres text[];
  v_my_intents text[];
  v_fresh boolean;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  -- Reciprocity, ruling 1: browsing requires a photo, not only appearing.
  if not exists (
    select 1
      from public.profile_photos pp
     where pp.user_id = v_me
       and pp.visibility = 'everyone'
  ) then
    raise exception 'no_photo'
      using errcode = 'P0046',
            hint = 'Add a photo visible to everyone before browsing matches.';
  end if;

  select p.genres, p.intents
    into v_my_genres, v_my_intents
    from public.profiles p
   where p.id = v_me;

  perform pg_advisory_xact_lock(hashtextextended(v_me::text, 0));

  select exists (
    select 1
      from public.match_offers mo
     where mo.viewer_id = v_me
       and mo.computed_at > now() - interval '24 hours'
  ) into v_fresh;

  if not v_fresh then
    delete from public.match_offers mo where mo.viewer_id = v_me;

    insert into public.match_offers
      (viewer_id, candidate_id, rank, score, reason)
    with my_artists as (
      select af.artist_id
        from public.artist_follows af
       where af.user_id = v_me
    ),
    my_songs as (
      -- source_id when the song came from a catalogue, a normalised
      -- title+artist otherwise, so a hand-typed song still matches the same
      -- hand-typed song. pinned_songs_source_consistent (0008) guarantees the
      -- pair agrees, so this cannot silently build a key from half a row.
      select case
               when ps.source_id is not null
                 then ps.source || ':' || ps.source_id
               else lower(btrim(ps.title)) || '|' || lower(btrim(ps.artist))
             end as song_key
        from public.pinned_songs ps
       where ps.user_id = v_me
    ),
    candidates as (
      select p.id, p.genres as cand_genres, p.intents as cand_intents
        from public.profiles p
       where p.id <> v_me
         -- M5: nobody in a blocked pair appears in the other's stack. Active
         -- blocks (is_hidden_from_me) AND any pair that has EVER had a block:
         -- an unblocked pair that never decided would otherwise reappear in
         -- each other's stack, where a swipe could never become a match,
         -- because decide_match() refuses to make an ever-blocked pair mutual.
         -- A card that cannot lead anywhere must not be shown.
         and not private.is_hidden_from_me(p.id)
         and not private.ever_blocked_pair(v_me, p.id)
         and p.display_name_set
         and exists (
           select 1
             from public.profile_photos pp
            where pp.user_id = p.id
              and pp.visibility = 'everyone'
         )
         and not exists (
           select 1
             from public.match_decisions md
            where md.viewer_id = v_me
              and md.candidate_id = p.id
         )
    ),
    scored as (
      select
        c.id,
        (
          select count(*)
            from public.artist_follows af
           where af.user_id = c.id
             and af.artist_id in (select ma.artist_id from my_artists ma)
        )::integer as shared_artists,
        (
          select count(*)
            from public.pinned_songs ps
           where ps.user_id = c.id
             and (case
                    when ps.source_id is not null
                      then ps.source || ':' || ps.source_id
                    else lower(btrim(ps.title)) || '|' || lower(btrim(ps.artist))
                  end) in (select s.song_key from my_songs s)
        )::integer as shared_songs,
        (
          select count(*)
            from unnest(c.cand_genres) g
           where g = any(v_my_genres)
        )::integer as shared_genres,
        (
          select count(*)
            from unnest(c.cand_intents) i
           where i = any(v_my_intents)
        )::integer as shared_intents
        from candidates c
    ),
    qualified as (
      select
        s.id,
        s.shared_artists,
        s.shared_songs,
        s.shared_genres,
        -- WEIGHTS, and why they are deliberately not flat.
        --
        -- A shared pinned SONG is the rarest signal there is: three slots
        -- each, so an overlap is almost always deliberate. A shared followed
        -- ARTIST is specific but cheaper, because nothing caps how many
        -- artists somebody follows. A shared GENRE is the weakest by a long
        -- way: seven broad buckets, up to seven picks each, so two people
        -- with nothing in common still share one or two by chance. Weighting
        -- them equally let that coincidence outrank real affinity, which is
        -- what these numbers fix -- one shared song now beats four shared
        -- genres, and one shared artist beats three.
        --
        -- Intent stays capped at ONE point however many align, because it is
        -- a tiebreaker and not a signal. A larger bonus -- and a mutual
        -- meet_someone is the one that would earn it -- would let dating
        -- intent outrank music, which is the opposite of what this app is.
        -- The THRESHOLD below stays unweighted: any single shared music
        -- signal admits a candidate, and the weights only order them.
        (s.shared_artists * 3) + (s.shared_songs * 4) + s.shared_genres
          + least(s.shared_intents, 1) as score
        from scored s
       -- Music only. Intent overlap never admits anybody on its own.
       where s.shared_artists + s.shared_songs + s.shared_genres >= 1
    )
    select
      v_me,
      q.id,
      row_number() over (order by q.score desc, q.id)::integer,
      q.score,
      -- First available, music only. Each branch names something both people
      -- chose, so none of it tells the viewer anything they did not already
      -- know about themselves.
      coalesce(
        (
          select 'You both follow ' || a.artist_name
            from public.artist_follows af
            join public.artists a on a.id = af.artist_id
           where af.user_id = q.id
             and af.artist_id in (
               select af2.artist_id
                 from public.artist_follows af2
                where af2.user_id = v_me
             )
           order by a.artist_name
           limit 1
        ),
        (
          select 'You both pinned ' || ps.title
            from public.pinned_songs ps
           where ps.user_id = q.id
             and (case
                    when ps.source_id is not null
                      then ps.source || ':' || ps.source_id
                    else lower(btrim(ps.title)) || '|' || lower(btrim(ps.artist))
                  end) in (
               select case
                        when ps2.source_id is not null
                          then ps2.source || ':' || ps2.source_id
                        else lower(btrim(ps2.title)) || '|' || lower(btrim(ps2.artist))
                      end
                 from public.pinned_songs ps2
                where ps2.user_id = v_me
             )
           order by ps.position
           limit 1
        ),
        (
          select 'You both like ' || g
            from public.profiles p3,
                 unnest(p3.genres) g
           where p3.id = q.id
             and g = any(v_my_genres)
           order by g
           limit 1
        )
      )
      from qualified q
     order by q.score desc, q.id
     limit 50;
  end if;

  return query
  select
    mo.id,
    mo.rank,
    p.display_name,
    (
      -- Lowest-numbered slot the viewer can actually see. Slot 1 is the
      -- primary, so this is slot 1 unless it is restricted.
      select pp.path
        from public.profile_photos pp
       where pp.user_id = mo.candidate_id
         and pp.visibility = 'everyone'
       order by pp.position
       limit 1
    ),
    mo.reason,
    p.genres,
    -- meet_someone is stripped unless the caller chose it too (0021).
    case
      when 'meet_someone' = any(v_my_intents) then p.intents
      else array_remove(p.intents, 'meet_someone')
    end
    from public.match_offers mo
    join public.profiles p on p.id = mo.candidate_id
   where mo.viewer_id = v_me
     and not exists (
       select 1
         from public.match_decisions md
        where md.viewer_id = v_me
          and md.candidate_id = mo.candidate_id
     )
     -- M5, and the one that matters most for the 24 hour cache: a block made
     -- AFTER this stack was built must apply to the offers already in it. The
     -- candidates CTE above only decides who gets cached; this decides who is
     -- shown, on every read, the same way decisions already are.
     and not private.is_hidden_from_me(mo.candidate_id)
     -- ...and a pair that has EVER had a block is filtered here too, not only
     -- when the stack is built. An offer cached before the block, and still
     -- cached after the unblock, is exactly the case that needs it.
     and not private.ever_blocked_pair(v_me, mo.candidate_id)
   order by mo.rank;
end;
$$;

comment on function public.my_matches() is
  'The caller''s ranked stack, built on demand and cached for 24 hours. Returns offer ids, never candidate ids. Requires the caller to have a photo set to everyone (P0046). Excludes anybody in a blocked pair, and any pair that has ever had a block, at build time and again on every read, so a block applies to offers that were already cached and an unblocked pair never comes back (0029).';

revoke all on function public.my_matches() from public;
revoke all on function public.my_matches() from anon;
grant execute on function public.my_matches() to authenticated;

-- ---------------------------------------------------------------------------
-- decide_match(), replaced
-- ---------------------------------------------------------------------------
create or replace function public.decide_match(
  p_offer_id uuid,
  p_decision text
)
returns table (
  mutual boolean,
  whatsapp text,
  instagram text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_candidate uuid;
  v_mutual boolean;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  -- A closed set, checked before anything is written. 22023 rather than a new
  -- code, following check_rate_limit's bucket guard in 0003.
  if p_decision is null or p_decision not in ('pass', 'hi') then
    raise exception 'invalid_decision'
      using errcode = '22023',
            hint = 'p_decision must be pass or hi.';
  end if;

  -- The offer must be one of MINE. This is the whole reason the client is
  -- given an offer id instead of a profile id: an id from somebody else's
  -- stack finds no row here, and an invented one finds no row either, so both
  -- get the same answer and neither learns anything.
  select mo.candidate_id
    into v_candidate
    from public.match_offers mo
   where mo.id = p_offer_id
     and mo.viewer_id = v_me;

  -- A hidden candidate (a blocked pair) is "no such offer", the same answer as
  -- an invented or somebody else's id, so a refusal teaches nothing about WHY.
  -- Nothing is written, so a block made after the stack was cached can never
  -- produce a decision.
  if v_candidate is null or private.is_hidden_from_me(v_candidate) then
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

  insert into public.match_decisions (viewer_id, candidate_id, decision)
  values (v_me, v_candidate, p_decision);

  v_mutual := p_decision = 'hi' and exists (
    select 1
      from public.match_decisions theirs
     where theirs.viewer_id = v_candidate
       and theirs.candidate_id = v_me
       and theirs.decision = 'hi'
  )
  -- A pair that has EVER had a block is never mutual, even after an unblock.
  -- The decision above is still recorded, silently; it just can no longer turn
  -- into a connection, so no handle comes back. my_connections() and the photo
  -- gate apply the same rule, and the three have to agree.
  and not private.ever_blocked_pair(v_me, v_candidate);

  return query
  select
    v_mutual,
    case when v_mutual then p.whatsapp end,
    case when v_mutual then p.instagram end
    from public.profiles p
   where p.id = v_candidate;
end;
$$;

comment on function public.decide_match(uuid, text) is
  'Records a final pass or say-hi for one of the caller''s own offers. Returns whether the pair is now mutual, and the other person''s handles only when it is. A pass tells nobody. A blocked pair is ''no such offer'' (P0047), and a pair that has ever had a block is never mutual (0029).';

revoke all on function public.decide_match(uuid, text) from public;
revoke all on function public.decide_match(uuid, text) from anon;
grant execute on function public.decide_match(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- my_connections(), replaced
-- ---------------------------------------------------------------------------
create or replace function public.my_connections()
returns table (
  connection_id uuid,
  display_name text,
  photo_path text,
  whatsapp text,
  instagram text,
  connected_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  return query
  select
    mine.id,
    p.display_name,
    (
      select pp.path
        from public.profile_photos pp
       where pp.user_id = mine.candidate_id
         and pp.visibility in ('everyone', 'matches')
       order by pp.position
       limit 1
    ),
    p.whatsapp,
    p.instagram,
    greatest(mine.created_at, theirs.created_at)
    from public.match_decisions mine
    join public.match_decisions theirs
      on theirs.viewer_id = mine.candidate_id
     and theirs.candidate_id = mine.viewer_id
     and theirs.decision = 'hi'
    join public.profiles p on p.id = mine.candidate_id
   where mine.viewer_id = v_me
     and mine.decision = 'hi'
     -- M5. A pair that has EVER had a block is excluded, whether or not the
     -- block is still active: a severed connection never returns. Blocking a
     -- connection therefore hides BOTH people's handles from BOTH people.
     and not private.ever_blocked_pair(mine.viewer_id, mine.candidate_id)
     -- Redundant today, because an active block is also an ever-block, and kept
     -- on purpose: suspension (0030) hides a member through this helper alone.
     and not private.is_hidden_from_me(mine.candidate_id)
   order by greatest(mine.created_at, theirs.created_at) desc;
end;
$$;

comment on function public.my_connections() is
  'The caller''s mutual matches, with handles. Keyed by match_decisions.id because an offer id dies with the 24-hour cache. Returns no profile ids. Excludes any pair that has ever had a block, so a severed connection never returns (0029).';

revoke all on function public.my_connections() from public;
revoke all on function public.my_connections() from anon;
grant execute on function public.my_connections() to authenticated;

-- ---------------------------------------------------------------------------
-- match_detail(), replaced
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

  -- A blocked pair is "no such offer", as in decide_match().
  if v_candidate is null or private.is_hidden_from_me(v_candidate) then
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
  'The photos (Everyone only, slot order) and the shared artists, songs and genres behind one of the caller''s match offers. Never returns the candidate''s id; the photo paths carry it inside the path (accepted, docs/SECURITY.md). Not the caller''s offer, no such offer, or a blocked pair: P0047. Already decided: P0048.';

revoke all on function public.match_detail(uuid) from public;
revoke all on function public.match_detail(uuid) from anon;
grant execute on function public.match_detail(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- ambient_queue(), replaced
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
     and t.artist_id <> v_me
     -- M5: nothing by an artist in a blocked pair is ever queued, in either
     -- direction. The same line is in all four selects below, because each one
     -- reads tracks as the OWNER and so cannot lean on the tracks policy.
     and not private.is_hidden_from_me(t.artist_id);
  if v_eligible <= c_size then
    v_chosen := array(
      select t.id
        from public.tracks t
       where t.status = 'published'
         and t.artist_id <> v_me
         and not private.is_hidden_from_me(t.artist_id)
    );
  else
    v_taste := array(
      select t.id
        from public.tracks t
       where t.status = 'published'
         and t.artist_id <> v_me
         and not private.is_hidden_from_me(t.artist_id)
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
         and not private.is_hidden_from_me(t.artist_id)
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
  'About 20 published tracks for the matches-screen band: half from the caller''s taste, half random, shuffled, never the caller''s own, never an artist in a blocked pair, never the same artist twice in a row when avoidable. Returns artist_id (public) and never audio_path.';

revoke all on function public.ambient_queue() from public;
revoke all on function public.ambient_queue() from anon;
grant execute on function public.ambient_queue() to authenticated;

-- ---------------------------------------------------------------------------
-- record_play(), replaced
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
      -- M5: a track by an artist in a blocked pair is as unplayable as an
      -- unpublished one, with the same answer, so nothing is revealed.
      and not private.is_hidden_from_me(t.artist_id)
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
  'Logs one deliberate (feed) play for the caller. Members only, published tracks only, never a track by an artist in a blocked pair, at most once per track per 30 minutes within source = feed. Ambient plays go through record_ambient_play().';

revoke all on function public.record_play(uuid) from public;
revoke all on function public.record_play(uuid) from anon;
grant execute on function public.record_play(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- record_ambient_play(), replaced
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
      -- M5: a track by an artist in a blocked pair is as unplayable as an
      -- unpublished one, with the same answer, so nothing is revealed.
      and not private.is_hidden_from_me(t.artist_id)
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
  'Logs one ambient (matches-screen band) play for the caller. Members only, published tracks only, never a track by an artist in a blocked pair, at most once per track per 30 minutes within source = ambient. Never counted by my_track_stats() or the referral active count.';

revoke all on function public.record_ambient_play(uuid) from public;
revoke all on function public.record_ambient_play(uuid) from anon;
grant execute on function public.record_ambient_play(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- log_ambient_tap(), replaced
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
      -- M5: a track by an artist in a blocked pair is as unplayable as an
      -- unpublished one, with the same answer, so nothing is revealed.
      and not private.is_hidden_from_me(t.artist_id)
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
  'Records that the caller opened an artist from the ambient band. At most one row per track per Lagos day; a repeat is silently ignored. Unknown, unpublished or hidden (blocked-pair) track raises P0049.';

revoke all on function public.log_ambient_tap(uuid) from public;
revoke all on function public.log_ambient_tap(uuid) from anon;
grant execute on function public.log_ambient_tap(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- artist_share_slug(), replaced
-- ---------------------------------------------------------------------------
create or replace function public.artist_share_slug(p_artist_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_member() then
    return null;
  end if;

  -- M5: an artist in a blocked pair has no share link for the caller. A null is
  -- already an ordinary answer here (no link, link off), so it says nothing.
  if private.is_hidden_from_me(p_artist_id) then
    return null;
  end if;

  return (
    select l.slug
      from public.referral_links l
     where l.owner_id = p_artist_id
       and l.kind = 'artist'
       and l.active
     limit 1
  );
end;
$$;

comment on function public.artist_share_slug(uuid) is
  'The slug behind the Share button on an artist page. Null for a non-member, for an artist with no active link, and for an artist in a blocked pair (0029).';

revoke all on function public.artist_share_slug(uuid) from public;
revoke all on function public.artist_share_slug(uuid) from anon;
grant execute on function public.artist_share_slug(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Policies
--
-- These are what make the feed, the artist page and playback follow a block
-- with no app change. They are the ONLY filter for anything that reads a table
-- as the caller; everything that reads as the owner (every SECURITY DEFINER
-- function above) has its own explicit call instead, which is why there are ten
-- of them.
-- ---------------------------------------------------------------------------

-- The owner always sees their own rows, hidden or not. Everybody else sees a
-- published track unless its artist is in a blocked pair with them.
--
-- Everything that gates on this policy follows without being touched: the feed,
-- the artist page, /api/play/[id], the audio storage read policy (its exists
-- subquery runs as the caller, so it sees through THIS policy) and the
-- saved_tracks insert check.
drop policy if exists tracks_select_published on public.tracks;
create policy tracks_select_published
  on public.tracks
  for select
  to authenticated
  using (
    public.is_member()
    and (
      artist_id = (select auth.uid())
      or (
        status = 'published'
        and not private.is_hidden_from_me(artist_id)
      )
    )
  );

-- An artist in a blocked pair is not a row to the other side: no page, no name
-- in a join, no 404-versus-403 to tell them apart. The artist's own row stays.
drop policy if exists artists_select_members on public.artists;
create policy artists_select_members
  on public.artists
  for select
  to authenticated
  using (
    public.is_member()
    and not private.is_hidden_from_me(id)
  );

-- "Saves stay but are filtered": the rows are not deleted by a block, but a
-- saved track by somebody in a blocked pair is not returned. It comes back with
-- an unblock. The check goes through the owner-reading helper because the track
-- itself is already invisible to the caller by the tracks policy above.
drop policy if exists saved_tracks_select_own on public.saved_tracks;
create policy saved_tracks_select_own
  on public.saved_tracks
  for select
  to authenticated
  using (
    public.is_member()
    and user_id = (select auth.uid())
    and not private.track_hidden_from_me(track_id)
  );

-- Following somebody in a blocked pair is refused. The follows are deleted at
-- block time, and without this a direct write could put one straight back.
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
    and not private.is_hidden_from_me(artist_id)
  );

commit;
