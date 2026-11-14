-- M4 matching: the on-demand ranked stack, its 24-hour cache, and the
-- handles a mutual pair exchanges.
--
-- The frozen product decisions are in docs/DECISIONS.md under
-- "Matching (M4, FROZEN 2026-11-13)". This file implements them and nothing
-- more; no app code depends on it yet.
--
-- ---------------------------------------------------------------------------
-- TWO TABLES, OPPOSITE LIFETIMES
--
-- match_offers is DISPOSABLE: ranks 1 to 50, deleted wholesale per viewer and
-- rebuilt when the 24-hour window lapses.
--
-- match_decisions is PERMANENT and insert-only.
--
-- They cannot be one table. Rebuilding the cache means deleting the viewer's
-- rows, which would erase the record of who they passed -- so a pass would
-- last until midnight and the shrinking stack would reset every morning.
-- Updating the rows in place instead would mean the cache could never be
-- cleanly rebuilt: every row would be ambiguous between "scored today" and
-- "decided in March", and the 50-row cap would be meaningless because decided
-- rows accumulate forever in the table being capped.
--
-- The split also makes "a pass is final" structural rather than enforced.
-- match_decisions has NO client grants, so there is no UPDATE privilege to
-- revoke -- only an INSERT the functions perform. Nobody can relax the rule
-- later by granting a column.
-- ---------------------------------------------------------------------------
--
-- WHAT A CLIENT NEVER RECEIVES
--
-- A candidate's profile id. docs/SECURITY.md forbids returning a person's id,
-- and a swipe still has to name who was swiped, so the client is handed
-- match_offers.id instead: an opaque token scoped to one viewer that dies with
-- the cache. decide_match() resolves it to a candidate internally and checks
-- the offer belongs to the caller. This is the arrangement 0022 already uses
-- for photos, where the client passes a photo's uuid and the function builds
-- the storage key from auth.uid().
--
-- One leak is ACCEPTED for the beta and written up in docs/SECURITY.md: a
-- signed URL for a candidate's photo carries the object key, and
-- profile_photos.path is generated from the owner's user_id (0022), so the
-- candidate's uuid reaches the browser through the image even though no
-- function returns it. The uuid is inert -- nothing takes one and tells you
-- anything -- and the /api/match-photo proxy that would close it is a
-- must-have by scale in docs/POST_BETA.md.
--
-- ---------------------------------------------------------------------------
-- Error codes: P0046 to P0048, continuing from P0045 (0024). THREE codes are
-- retired and are not reused here: P0010 and P0037, never raised, and P0005,
-- which 0026 made unraisable. P0031 not_a_member is reused as-is, and a bad
-- p_decision raises 22023 rather than a new code, following the bucket guard
-- in 0003. Never P0004.
--
-- THIS FILE IS WRAPPED IN begin/commit. It alters profiles, creates two
-- tables, replaces can_view_photo() and creates three functions; a failure
-- part-way through would leave the photo gate referring to a match_decisions
-- table that exists while the functions that write it do not. If it errors
-- mid-run, `rollback;` before anything else.
-- ---------------------------------------------------------------------------

begin;

-- ---------------------------------------------------------------------------
-- profiles: the two handle columns
--
-- Both nullable: a member can connect without filling either in, and an empty
-- connection card is a product problem rather than a data one.
--
-- NO new read policy is needed, and that is worth stating. profiles_select_own
-- (0001) already limits a SELECT to the caller's own row, so these columns are
-- unreadable for anybody else by the same rule that protects every other
-- column on the table. The only path to somebody else's handle is
-- my_connections() below, which requires a mutual 'hi'.
--
-- The shapes are constrained rather than trusted. E.164 for the number and
-- Instagram's own charset for the handle, which between them make a control
-- character, a newline or a scrap of markup unrepresentable -- the same
-- reasoning as pinned_songs_title_no_control in 0006.
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists whatsapp text,
  add column if not exists instagram text;

alter table public.profiles
  drop constraint if exists profiles_whatsapp_shape;

alter table public.profiles
  add constraint profiles_whatsapp_shape
  check (whatsapp is null or whatsapp ~ '^\+[1-9][0-9]{7,14}$');

alter table public.profiles
  drop constraint if exists profiles_instagram_shape;

alter table public.profiles
  add constraint profiles_instagram_shape
  check (instagram is null or instagram ~ '^[A-Za-z0-9._]{1,30}$');

comment on column public.profiles.whatsapp is
  'E.164 with a leading +, or null. Shown to a mutual match only, through my_connections() (0027). Never selectable by anybody else: profiles_select_own limits SELECT to the own row.';
comment on column public.profiles.instagram is
  'Instagram handle without the @, or null. Same visibility rule as whatsapp.';

-- Additive: Postgres merges column privileges, so this leaves the
-- display_name/genres/intents/photo_visibility grant from 0006 intact.
grant update (whatsapp, instagram) on public.profiles to authenticated;

-- ---------------------------------------------------------------------------
-- match_offers -- the 24-hour cache
--
-- One row per (viewer, candidate) in the viewer's current stack. `rank` is
-- stored rather than recomputed so that a half-worked-through stack keeps its
-- order: recomputing on every read could reshuffle the cards underneath
-- somebody mid-session.
--
-- `reason` is frozen at compute time for the same reason, and is MUSIC ONLY --
-- a shared artist, song or genre, never an intent. A reason mentioning an
-- intent would break the mutual-visibility rule for meet_someone (0021): a
-- card reading "you both want to meet someone" tells the viewer what the other
-- person picked whether or not they picked it too.
-- ---------------------------------------------------------------------------
create table if not exists public.match_offers (
  id uuid primary key default gen_random_uuid(),
  viewer_id uuid not null references public.profiles (id) on delete cascade,
  candidate_id uuid not null references public.profiles (id) on delete cascade,
  rank integer not null,
  score integer not null,
  reason text,
  computed_at timestamptz not null default now(),
  constraint match_offers_rank_range check (rank between 1 and 50),
  constraint match_offers_score_nonneg check (score >= 0),
  constraint match_offers_not_self check (viewer_id <> candidate_id),
  constraint match_offers_reason_no_control
    check (reason is null or reason !~ '[[:cntrl:]]'),
  constraint match_offers_one_per_pair unique (viewer_id, candidate_id)
);

comment on table public.match_offers is
  'Disposable 24-hour cache of a viewer''s ranked stack, at most 50 rows per viewer. Deleted wholesale and rebuilt by my_matches(). Decisions live in match_decisions, which outlives this table on purpose. No client grants.';
comment on column public.match_offers.id is
  'The ONLY identifier a client receives for a candidate. Opaque, scoped to one viewer, and dead as soon as the cache is rebuilt.';
comment on column public.match_offers.rank is
  '1 to 50. Stored so a stack keeps its order across reads within the 24-hour window.';
comment on column public.match_offers.reason is
  'Music only: a shared artist, song or genre. Never an intent -- see the table''s notes in 0027 and the meet_someone rule in docs/DECISIONS.md.';

create index if not exists match_offers_viewer_rank_idx
  on public.match_offers (viewer_id, rank);

-- ---------------------------------------------------------------------------
-- match_decisions -- permanent, insert-only
--
-- One row per DIRECTED decision: (viewer_id decided `decision` about
-- candidate_id). Mutual is both rows existing with 'hi', which means there is
-- no pair-state column to drift out of step, and a pass has exactly the same
-- shape as a hi.
--
-- `id` is a surrogate key and the pair is a unique constraint rather than the
-- primary key. That is deliberate: once a pair is mutual, the offer that
-- produced it is deleted by the next cache rebuild, so my_connections() needs
-- a durable handle to return -- and it cannot return the other person's
-- profile id. The decision row's own id is that handle, and it is also what
-- M5's block will key on.
--
-- A member who passed YOU has a row where they are the viewer. Your stack
-- filters on rows where YOU are the viewer, so their pass is invisible to that
-- filter and they stay in your stack. That is the silent pass: nothing
-- anywhere lets the passed person find out.
-- ---------------------------------------------------------------------------
create table if not exists public.match_decisions (
  id uuid primary key default gen_random_uuid(),
  viewer_id uuid not null references public.profiles (id) on delete cascade,
  candidate_id uuid not null references public.profiles (id) on delete cascade,
  decision text not null,
  created_at timestamptz not null default now(),
  constraint match_decisions_known check (decision in ('pass', 'hi')),
  constraint match_decisions_not_self check (viewer_id <> candidate_id),
  constraint match_decisions_one_per_pair unique (viewer_id, candidate_id)
);

comment on table public.match_decisions is
  'Permanent, insert-only record of who decided what about whom. Never updated and never deleted: a pass and a say-hi are both final, and there is no UPDATE grant to revoke because there are no client grants at all. Cutting somebody off after a connection is M5''s block, not an undo here.';
comment on column public.match_decisions.id is
  'Durable handle for a connection, returned by my_connections(). Needed because the offer that produced the decision is deleted by the next cache rebuild.';

-- The unique constraint indexes (viewer_id, candidate_id), which answers "have
-- I decided about this person". This one answers the reverse -- "did they say
-- hi to me" -- which is the mutual check, run once per connection row.
create index if not exists match_decisions_reverse_idx
  on public.match_decisions (candidate_id, viewer_id);

-- ---------------------------------------------------------------------------
-- No client access to either table.
--
-- RLS is on because every table in this schema has it, and there are no
-- policies, so a direct select returns nothing even if a grant were ever added
-- by accident. The three SECURITY DEFINER functions below are the only way in
-- and out -- the same arrangement profile_photos uses (0022).
-- ---------------------------------------------------------------------------
alter table public.match_offers enable row level security;
alter table public.match_decisions enable row level security;

revoke all on public.match_offers from public;
revoke all on public.match_offers from anon, authenticated;
revoke all on public.match_decisions from public;
revoke all on public.match_decisions from anon, authenticated;

-- ---------------------------------------------------------------------------
-- can_view_photo(), replaced to add the matched-pair branch
--
-- 0022 left this note on the function: "M4 adds the matched-pair branch here
-- and nowhere else." This is that change, and nothing else about the function
-- moves -- same signature, same return type, so no 42P13 risk.
--
-- 'matches' now means a MUTUAL connection, not "somebody in my stack". A photo
-- marked 'matches' is therefore invisible on a card, which is exactly why the
-- stack requires a photo marked 'everyone': the requirement is about what a
-- stranger can actually see.
--
-- M5: the blocked-pair test goes at the TOP of this function, before the owner
-- branch, and must return false. A blocked pair that still had mutual 'hi'
-- rows would otherwise keep seeing each other's photos.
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
  'Whether the caller may see the object at p_path. Members only; the owner for anything in their own folder; everybody else where the row says everyone, or where it says matches AND the two have exchanged a mutual hi (0027). M5 adds the blocked-pair test at the top.';

revoke all on function public.can_view_photo(text) from public;
revoke all on function public.can_view_photo(text) from anon;
grant execute on function public.can_view_photo(text) to authenticated;

-- ---------------------------------------------------------------------------
-- my_matches() -- the stack, built or read
--
-- VOLATILE, not stable: it writes. A GET that writes is unusual enough to say
-- out loud, and it is why the advisory lock is here. Two tabs opening /matches
-- at the same moment would otherwise both find the cache stale and both try to
-- fill it; the lock is transaction-scoped, so the second call waits and then
-- finds the first one's rows. hashtextextended(text, bigint) is the
-- two-argument form pg_advisory_xact_lock(bigint) needs, and the id is
-- text-formatted so the hash input is stable across Postgres versions.
--
-- THE SHRINK IS APPLIED AT READ TIME, not by deleting from the cache. A
-- decided candidate is filtered out of the returned rows and also excluded
-- from the next rebuild, so the stack gets shorter immediately and stays
-- shorter across a reload, a new device and a cache rebuild -- because the
-- filter joins the permanent table rather than reading a flag on the cache.
--
-- THE THRESHOLD IS MUSIC ONLY: at least one shared artist, song or genre.
-- Intent overlap adds a point to the score but never admits somebody on its
-- own, because a card that qualified on intent alone would have an empty
-- reason block.
--
-- WHAT IS EXCLUDED, and why each one:
--   * the caller;
--   * anybody with no photo set to 'everyone' -- a card with nothing on it
--     wastes both people's attention, and 'everyone' is the visibility a
--     stranger can actually see;
--   * anybody whose display_name_set is false, because a name derived from an
--     email must never be shown (docs/DECISIONS.md);
--   * anybody the caller has already decided about.
--   * M5: blocked pairs, both directions.
--
-- The returned intents are FILTERED: meet_someone is stripped unless the
-- caller chose it too (0021's rule). Everything else is shown freely.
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
   order by mo.rank;
end;
$$;

comment on function public.my_matches() is
  'The caller''s ranked stack, built on demand and cached for 24 hours. Returns offer ids, never candidate ids. Requires the caller to have a photo set to everyone (P0046).';

revoke all on function public.my_matches() from public;
revoke all on function public.my_matches() from anon;
grant execute on function public.my_matches() to authenticated;

-- ---------------------------------------------------------------------------
-- decide_match() -- pass or say hi, once, for ever
--
-- Returns whether THIS decision made the pair mutual, and the other person's
-- handles when it did. Both are safe to return at that moment and only at
-- that moment: mutual means both people have consented, which is the whole
-- condition the handles are gated on.
--
-- A 'pass' always reports mutual = false and null handles. Nothing in the
-- database or the app ever tells the other person they were passed.
--
-- It does NOT check whether the candidate also holds an offer for the caller,
-- and that is deliberate: saying hi to somebody who already passed you is
-- allowed (ruling 3), wasted, and silent. Refusing it would leak their pass.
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

  insert into public.match_decisions (viewer_id, candidate_id, decision)
  values (v_me, v_candidate, p_decision);

  v_mutual := p_decision = 'hi' and exists (
    select 1
      from public.match_decisions theirs
     where theirs.viewer_id = v_candidate
       and theirs.candidate_id = v_me
       and theirs.decision = 'hi'
  );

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
  'Records a final pass or say-hi for one of the caller''s own offers. Returns whether the pair is now mutual, and the other person''s handles only when it is. A pass tells nobody.';

revoke all on function public.decide_match(uuid, text) from public;
revoke all on function public.decide_match(uuid, text) from anon;
grant execute on function public.decide_match(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- my_connections() -- the durable list of mutual matches
--
-- This exists because an offer id does not survive the next cache rebuild. A
-- pair that connected on Monday has no offer by Tuesday, so the connection
-- needs its own handle: match_decisions.id, which is permanent.
--
-- connected_at is the LATER of the two hellos, because that is the moment the
-- pair became mutual -- the first hello was one-sided and the other person did
-- not know about it.
--
-- The photo here may be a 'matches' one, which a card could not show: the pair
-- is mutual now, so can_view_photo() admits it and the signed URL will work.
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
   order by greatest(mine.created_at, theirs.created_at) desc;
end;
$$;

comment on function public.my_connections() is
  'The caller''s mutual matches, with handles. Keyed by match_decisions.id because an offer id dies with the 24-hour cache. Returns no profile ids.';

revoke all on function public.my_connections() from public;
revoke all on function public.my_connections() from anon;
grant execute on function public.my_connections() to authenticated;

commit;
