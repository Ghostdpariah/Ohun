-- M3c revised: six photo slots per person, each with its own visibility.
--
-- Replaces the single profiles.photo_path with a table. The column is NOT
-- dropped here and nothing stops writing it yet: 0013's set_my_photo() and
-- clear_my_photo() still exist and still work, so the app can move over one
-- screen at a time. Dropping the column is a later migration, once nothing
-- reads it.
--
-- ---------------------------------------------------------------------------
-- APPLY 0022 AND 0023 TOGETHER, IN THAT ORDER.
--
-- artist_photo_path() is rewritten at the bottom of this file to read the new
-- table, which is EMPTY until 0023 backfills it. Between the two, every artist
-- page loses its picture. Nothing is damaged and 0023 restores it, but do not
-- stop in the middle and do not apply 0022 to production on its own.
-- ---------------------------------------------------------------------------
--
-- Error codes: P0035, P0036 and P0038, continuing from P0034 (0019). P0037 is
-- NOT used — it was the artist slot-1 refusal, which was dropped — so it is
-- free alongside P0010, and the next migration continues from P0038.
-- P0013-P0016 are
-- REUSED where the meaning is identical — object missing, size, type — rather
-- than minting parallel codes for the same three failures, so the app keeps
-- one mapping. P0010 is still free and still stays that way. Never P0004.

-- ---------------------------------------------------------------------------
-- profile_photos
--
-- position is a SLOT, not an order. Deleting slot 3 leaves slot 3 empty and
-- slots 4-6 where they were; nothing shifts up. That is why position is a
-- plain integer with a unique constraint rather than an ordering maintained by
-- a trigger — the hole is the feature, and a renumbering pass is exactly the
-- kind of thing that goes wrong while somebody is uploading.
--
-- path is GENERATED, not supplied. The storage key is <user_id>/<photo id>.webp
-- and both halves are columns of this row, so the database computes it and a
-- wrong path is unrepresentable. 0013 took a path from the client and checked
-- its shape with a constraint; this removes the check by removing the input.
--
-- Decoupled from position on purpose: moving a photo between slots, if that
-- ever lands, is an UPDATE of one integer and no object is touched.
-- ---------------------------------------------------------------------------
create table if not exists public.profile_photos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  position integer not null,
  visibility text not null default 'everyone',
  created_at timestamptz not null default now(),
  path text generated always as (
    user_id::text || '/' || id::text || '.webp'
  ) stored,
  constraint profile_photos_position_range check (position between 1 and 6),
  constraint profile_photos_visibility_known
    check (visibility in ('everyone', 'matches', 'hidden')),
  constraint profile_photos_one_per_slot unique (user_id, position)
);

comment on table public.profile_photos is
  'Up to six photos per member, one per slot. Slot 1 is the primary: the nav avatar and the artist page. No client grants; everything goes through the functions below.';
comment on column public.profile_photos.position is
  'Slot 1 to 6. Deleting a slot leaves it empty; nothing shifts up.';
comment on column public.profile_photos.visibility is
  'everyone | matches | hidden. Defaults to everyone for NEW rows; 0023 carries the old per-profile value across so no existing photo widens.';
comment on column public.profile_photos.path is
  'Generated storage key in the private avatars bucket. Never supplied by a client — it is computed from user_id and id, so it cannot point anywhere else.';

create index if not exists profile_photos_user_idx
  on public.profile_photos (user_id, position);

-- ---------------------------------------------------------------------------
-- No client access at all.
--
-- RLS is enabled because every table in this schema has it, but there are
-- deliberately NO policies: a policy without a grant is inert, and the grants
-- are revoked. Every read and write below goes through a SECURITY DEFINER
-- function, which is what docs/SECURITY.md prescribes and what referral_links
-- and app_settings already do.
--
-- A SELECT policy would be the wrong shape anyway. It would have to expose
-- user_id, which is a person's id, to return anything at all.
-- ---------------------------------------------------------------------------
alter table public.profile_photos enable row level security;

revoke all on table public.profile_photos from anon;
revoke all on table public.profile_photos from authenticated;
revoke all on table public.profile_photos from public;

-- ---------------------------------------------------------------------------
-- No special rule for an artist's slot 1.
--
-- An earlier draft had a trigger refusing 'hidden' on slot 1 for anybody with
-- an artists row. It was dropped deliberately, because it stopped one of the
-- four ways an artist page ends up with no picture — 'matches' has the same
-- public effect, deleting the slot is allowed since holes are the design, and
-- never uploading one was always allowed — so it bought a speed bump and no
-- guarantee, at the cost of a visibility control that could refuse.
--
-- An artist is therefore free to restrict slot 1, artist_photo_path() returns
-- null, and the artist page falls back to the initial. Every caller of that
-- function already handles null, because it has always been able to return it.
--
-- The consequence to keep in mind: the control means exactly what it says for
-- everybody, including artists. There is no row where a setting is quietly
-- overridden because of who owns it.
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- can_view_photo()
--
-- One question, per OBJECT rather than per person: may the caller see the file
-- at p_path? It takes the storage key because the storage policy has a name
-- and nothing else, and because that keeps the parsing in one place.
--
--   * members only, first, so no later branch is reachable by a session that
--     has not finished onboarding;
--   * the owner always, for ANY object in their own folder, recorded or not.
--     That is deliberate: an object uploaded and not yet recorded has no row,
--     and its uploader still has to be able to see it;
--   * everybody else only where a row says 'everyone'.
--
-- 'matches' therefore resolves to owner-only TODAY, because matching does not
-- exist yet. That is the one branch M4 changes, and it changes here and
-- nowhere else — every reader of a photo comes through this function.
--
-- Note what is NOT special-cased: an artist. 0013 let any member see any
-- artist's photo regardless of the visibility column, which was fine when the
-- column was unused. Now the column is the answer, so an artist whose slot 1
-- is 'matches' has an artist page with no picture, exactly as the setting says.
-- The control must not lie about what it does.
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
begin
  if not public.is_member() then
    return false;
  end if;

  if p_path is null then
    return false;
  end if;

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

  if (select auth.uid()) = v_owner then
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
       and pp.visibility = 'everyone'
  );
end;
$$;

comment on function public.can_view_photo(text) is
  'Whether the caller may see the object at p_path. Members only; the owner for anything in their own folder; everybody else only where the row says everyone. M4 adds the matched-pair branch here and nowhere else.';

revoke all on function public.can_view_photo(text) from public;
revoke all on function public.can_view_photo(text) from anon;
grant execute on function public.can_view_photo(text) to authenticated;

-- ---------------------------------------------------------------------------
-- storage.objects read policy, replaced
--
-- The insert and delete policies from 0013 are unchanged and still correct:
-- both key on the first path segment, which is still the owner's id.
--
-- Only the read rule moves, from "can you see this person's avatar" to "can
-- you see this object". Visibility is per photo now, so the old question no
-- longer has an answer.
-- ---------------------------------------------------------------------------
drop policy if exists avatars_read_visible on storage.objects;
create policy avatars_read_visible
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'avatars'
    and public.can_view_photo(name)
  );

-- ---------------------------------------------------------------------------
-- my_photos()
--
-- The caller's own slots, for the photo grid. Returns the generated path
-- rather than an id the app would have to turn into one, and the app exchanges
-- each path for a short-lived signed URL on the server.
--
-- No other person's photos, ever: this is scoped to auth.uid() and there is no
-- argument to point it elsewhere.
--
-- THE OUTPUT COLUMN IS `slot`, NOT `position`, and that is not a style choice.
-- `position` is a col_name_keyword in Postgres: legal as a column name, which
-- is why the table above declares one and why pinned_songs has had one since
-- 0006 — but NOT legal as a name in a `returns table (...)` list, which the
-- grammar parses as a parameter list. Writing it there is a 42601 at create
-- time. Quoting it as "position" would also work and was rejected: every
-- caller and every later edit would have to remember the quotes, and
-- forgetting them reproduces exactly this error.
--
-- So the app reads `slot` from this function and `position` everywhere else.
-- ---------------------------------------------------------------------------
create or replace function public.my_photos()
returns table (
  slot integer,
  path text,
  visibility text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select pp.position, pp.path, pp.visibility, pp.created_at
    from public.profile_photos pp
   where pp.user_id = (select auth.uid())
   order by pp.position;
$$;

comment on function public.my_photos() is
  'The caller''s own photo slots, in slot order. Never anybody else''s. The slot number comes back as `slot`: `position` is a reserved column-name keyword and cannot be a returns-table output name.';

revoke all on function public.my_photos() from public;
revoke all on function public.my_photos() from anon;
grant execute on function public.my_photos() to authenticated;

-- ---------------------------------------------------------------------------
-- set_photo_slot()
--
-- Records an uploaded object into a slot, replacing whatever was there.
--
-- The app generates a uuid, uploads to <its id>/<that uuid>.webp, then calls
-- this with the uuid. It never sends a path: the path is generated from the
-- caller's own id, so a client cannot record an object belonging to somebody
-- else even by trying.
--
-- RETURNS THE DISPLACED PATH, or null. The app deletes that object afterwards
-- — in that order, because a delete that happened first and a failure here
-- would leave a slot pointing at a file that no longer exists.
--
-- The object is verified the same three ways 0013 verified it, reusing the
-- same error codes: it must exist, its measured size must be within the
-- bucket limit, and its declared type must be image/webp. The bucket enforces
-- two of those as well; this is the layer that notices if the bucket config
-- ever drifts.
-- ---------------------------------------------------------------------------
create or replace function public.set_photo_slot(
  p_position integer,
  p_photo_id uuid
)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_path text;
  v_old text;
  v_metadata jsonb;
  v_size bigint;
  v_mimetype text;
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = 'P0001';
  end if;

  if not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0002';
  end if;

  if p_position is null or p_position not between 1 and 6 then
    raise exception 'photo_position_invalid'
      using errcode = 'P0035',
            hint = 'There are six slots, numbered 1 to 6.';
  end if;

  if p_photo_id is null then
    raise exception 'photo_path_invalid'
      using errcode = 'P0013',
            hint = 'Upload the photo first, then record it.';
  end if;

  -- Built from the caller's id, never compared against something they sent.
  v_path := v_uid::text || '/' || p_photo_id::text || '.webp';

  select o.metadata into v_metadata
    from storage.objects o
   where o.bucket_id = 'avatars'
     and o.name = v_path;

  if not found then
    raise exception 'photo_object_missing'
      using errcode = 'P0014',
            hint = 'Upload the photo before recording it.';
  end if;

  v_size := coalesce((v_metadata->>'size')::bigint, 0);
  v_mimetype := v_metadata->>'mimetype';

  -- <= 0 also catches missing metadata, which would otherwise slip through as
  -- "not too large".
  if v_size <= 0 or v_size > 1048576 then
    raise exception 'photo_size_invalid'
      using errcode = 'P0015',
            hint = 'Keep the photo under 1 MB.';
  end if;

  -- is distinct from, not <>, so a missing value is rejected rather than
  -- evaluating to null and passing.
  if v_mimetype is distinct from 'image/webp' then
    raise exception 'photo_type_invalid'
      using errcode = 'P0016',
            hint = 'Photos are re-encoded to WebP in the browser.';
  end if;

  -- The outgoing photo's path, read before it is removed. Its visibility is
  -- deliberately NOT carried over to the new row: replacing a picture is a new
  -- decision about a new picture, and silently inheriting a setting the person
  -- cannot see at that moment is how a photo ends up more visible than they
  -- meant. The new row takes the column default and the UI shows it inline.
  delete from public.profile_photos pp
   where pp.user_id = v_uid
     and pp.position = p_position
  returning pp.path into v_old;

  insert into public.profile_photos (id, user_id, position)
  values (p_photo_id, v_uid, p_position);

  return v_old;
end;
$$;

comment on function public.set_photo_slot(integer, uuid) is
  'Records an uploaded object into a slot and returns the displaced path, or null. The path is built from the caller''s own id; no client supplies one. New rows take the default visibility rather than inheriting the replaced photo''s.';

revoke all on function public.set_photo_slot(integer, uuid) from public;
revoke all on function public.set_photo_slot(integer, uuid) from anon;
grant execute on function public.set_photo_slot(integer, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- clear_photo_slot()
--
-- Empties a slot and returns the path so the app can delete the object, in
-- that order and for the same reason as above. The slot stays empty; nothing
-- shifts up.
--
-- Returns null when the slot was already empty, which is not an error: a
-- double tap should not produce a failure page.
-- ---------------------------------------------------------------------------
create or replace function public.clear_photo_slot(p_position integer)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_old text;
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = 'P0001';
  end if;

  if not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0002';
  end if;

  if p_position is null or p_position not between 1 and 6 then
    raise exception 'photo_position_invalid'
      using errcode = 'P0035',
            hint = 'There are six slots, numbered 1 to 6.';
  end if;

  delete from public.profile_photos pp
   where pp.user_id = v_uid
     and pp.position = p_position
  returning pp.path into v_old;

  return v_old;
end;
$$;

comment on function public.clear_photo_slot(integer) is
  'Empties one slot and returns the path of the object to delete, or null if it was already empty. Leaves a hole; nothing shifts up.';

revoke all on function public.clear_photo_slot(integer) from public;
revoke all on function public.clear_photo_slot(integer) from anon;
grant execute on function public.clear_photo_slot(integer) to authenticated;

-- ---------------------------------------------------------------------------
-- set_photo_visibility()
--
-- The inline control under each slot. It refuses an unknown value and an empty
-- slot, and nothing else: there is no owner whose setting is overridden, and
-- no slot where a value is unavailable.
-- ---------------------------------------------------------------------------
create or replace function public.set_photo_visibility(
  p_position integer,
  p_visibility text
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_found boolean;
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = 'P0001';
  end if;

  if not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0002';
  end if;

  if p_position is null or p_position not between 1 and 6 then
    raise exception 'photo_position_invalid'
      using errcode = 'P0035',
            hint = 'There are six slots, numbered 1 to 6.';
  end if;

  -- Checked here as well as by the constraint so a bad value reads as its own
  -- refusal rather than as a 23514 naming a constraint the caller cannot see.
  if p_visibility is null
     or p_visibility not in ('everyone', 'matches', 'hidden') then
    raise exception 'photo_visibility_invalid'
      using errcode = 'P0036',
            hint = 'One of everyone, matches, hidden.';
  end if;

  update public.profile_photos pp
     set visibility = p_visibility
   where pp.user_id = v_uid
     and pp.position = p_position
  returning true into v_found;

  -- Its own code, not P0035. "That slot number does not exist" and "that slot
  -- is empty" are different sentences, and a shared SQLSTATE would leave the
  -- app unable to tell them apart — it maps photo failures on the code.
  if v_found is null then
    raise exception 'photo_slot_empty'
      using errcode = 'P0038',
            hint = 'There is no photo in that slot.';
  end if;
end;
$$;

comment on function public.set_photo_visibility(integer, text) is
  'Sets one slot''s visibility to everyone, matches or hidden. Refuses an unknown value (P0036) and an empty slot (P0038); no owner is special-cased.';

revoke all on function public.set_photo_visibility(integer, text) from public;
revoke all on function public.set_photo_visibility(integer, text) from anon;
grant execute on function public.set_photo_visibility(integer, text) to authenticated;

-- ---------------------------------------------------------------------------
-- artist_photo_path(), rewritten
--
-- Same signature and same return type as 0015, so create or replace is happy
-- and there is no 42P13 risk.
--
-- It now reads slot 1 of the new table and gates on can_view_photo() rather
-- than can_view_avatar(), so the per-photo setting is what decides. Null is
-- still a normal answer and every caller already handles it.
--
-- EMPTY UNTIL 0023 RUNS. See the warning at the top of this file.
-- ---------------------------------------------------------------------------
create or replace function public.artist_photo_path(p_artist_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select pp.path
    from public.profile_photos pp
   where pp.user_id = p_artist_id
     and pp.position = 1
     and public.can_view_photo(pp.path)
   limit 1;
$$;

comment on function public.artist_photo_path(uuid) is
  'Slot 1 for p_artist_id, or null when can_view_photo() refuses. Reads profile_photos since 0022; the old profiles.photo_path is no longer consulted.';

revoke all on function public.artist_photo_path(uuid) from public;
revoke all on function public.artist_photo_path(uuid) from anon;
grant execute on function public.artist_photo_path(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- What this leaves open
--
-- 1. The default is 'everyone'. Until now a non-artist's photo was visible to
--    nobody but themselves, and an artist's to every member regardless of the
--    setting. From here a NEW photo is visible to every member unless its
--    owner says otherwise. That is a deliberate widening and the inline
--    control is its mitigation — but design/README.md and docs/DECISIONS.md
--    both still record "default Matches only", and one of the two has to
--    change.
--
-- 2. An artist page can now be photo-less by its owner's choice, because the
--    slot-1 rule was dropped on purpose. /artists/[id] already handles a null
--    path and shows the initial; nothing needs changing for it, but it is now
--    a state somebody can reach deliberately rather than only by never having
--    uploaded.
--
-- 3. profiles.photo_path and profiles.photo_visibility are untouched and still
--    written by 0013's set_my_photo()/clear_my_photo(). Nothing reads
--    photo_path any more after 0023. Dropping both columns and both functions
--    is a later migration, once the app is entirely on this model.
-- ---------------------------------------------------------------------------
