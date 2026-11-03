-- M3a: artists and tracks.
--
-- An artist is a person with an extra row, not a flag on their profile. That
-- keeps the artist name in one place, keeps profiles readable only by their
-- owner, and gives the feed a table it is allowed to read.
--
-- Nothing in this file is writable by the client except one narrow UPDATE:
-- publishing is public.publish_track(), removal is public.remove_my_track(),
-- and both are SECURITY DEFINER with the caller's identity taken from auth.uid()
-- rather than from an argument.

-- ---------------------------------------------------------------------------
-- artists
--
-- id references profiles so an artist necessarily has a profile, and deleting
-- the person cascades here and onward to their tracks. There is deliberately
-- no separate artists.id sequence: one person, one artist row, one name.
-- ---------------------------------------------------------------------------
create table if not exists public.artists (
  id uuid primary key references public.profiles (id) on delete cascade,
  artist_name text not null,
  created_at timestamptz not null default now(),
  constraint artists_name_length check (char_length(artist_name) between 1 and 40),
  constraint artists_name_not_blank check (btrim(artist_name) <> ''),
  constraint artists_name_no_control check (artist_name !~ '[[:cntrl:]]')
);

comment on table public.artists is
  'One row per person who may publish tracks. Created by an admin in the SQL editor; there is no client INSERT path.';
comment on column public.artists.artist_name is
  'Shown on the feed. Writable only by the artist, for their own row.';

-- Two artists may not share a name. Case- and whitespace-insensitive, because
-- "Kemi O." and " kemi o. " are the same name to a listener scanning the feed
-- and the same name to anyone impersonating one. The index covers the
-- artist_name UPDATE grant in the same way the table check covers INSERT.
create unique index if not exists artists_name_unique
  on public.artists (lower(btrim(artist_name)));

-- ---------------------------------------------------------------------------
-- is_artist()
--
-- SECURITY DEFINER so policies and triggers can ask "is the caller an artist"
-- without depending on the caller's own read access to public.artists. Pinned
-- search_path and fully qualified names, like every other helper here.
-- ---------------------------------------------------------------------------
create or replace function public.is_artist()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.artists
    where id = (select auth.uid())
  );
$$;

comment on function public.is_artist() is
  'True when the caller has a public.artists row. Used by RLS, publish_track() and the storage policies.';

-- Granted to anon as well as authenticated, deliberately. The storage insert
-- policies below call this function, and storage evaluates an INSERT policy for
-- every role that can reach storage.objects — including anon. If anon cannot
-- execute it, the policy raises rather than returning false, and the failure
-- surfaces as a confusing 403 on an upload rather than a clean refusal. The
-- function is a boolean about the caller's own row, so there is nothing to leak.
revoke all on function public.is_artist() from public;
grant execute on function public.is_artist() to anon, authenticated;

-- ---------------------------------------------------------------------------
-- tracks
--
-- audio_path is not null because a row only exists once the audio object does:
-- the browser uploads first, then calls publish_track(), which verifies the
-- object against storage.objects before inserting.
-- ---------------------------------------------------------------------------
create table if not exists public.tracks (
  id uuid primary key default gen_random_uuid(),
  artist_id uuid not null references public.artists (id) on delete cascade,
  title text not null,
  genre text not null,
  cover_path text,
  cover_thumb_path text,
  audio_path text not null,
  size_bytes integer not null,
  rights_confirmed_at timestamptz not null,
  status text not null default 'published',
  created_at timestamptz not null default now(),

  constraint tracks_title_length check (char_length(title) between 1 and 80),
  constraint tracks_title_not_blank check (btrim(title) <> ''),
  constraint tracks_title_no_control check (title !~ '[[:cntrl:]]'),

  -- Mirrors src/lib/tracks/constants.ts. "Other" exists for tracks only: the
  -- profile vocabulary in 0006 deliberately does not have it.
  constraint tracks_genre_known check (
    genre in (
      'Afrobeats', 'Amapiano', 'Hip-hop', 'R&B', 'Gospel', 'Highlife', 'Alté',
      'Other'
    )
  ),

  constraint tracks_size_bytes_range check (size_bytes between 1 and 10485760),

  -- No DELETE policy and no delete grant: removal is a status change, so the
  -- object and the row both survive for the report/block flow in M4.
  constraint tracks_status_known check (status in ('published', 'removed'))
);

comment on table public.tracks is
  'Published audio. Inserted only by public.publish_track(); status is changed only by public.remove_my_track().';
comment on column public.tracks.audio_path is
  'Object path inside the private audio bucket: <artist_id>/<uuid>.mp3|.m4a.';
comment on column public.tracks.size_bytes is
  'Audio object size in bytes, copied from storage.objects.metadata by publish_track().';
comment on column public.tracks.rights_confirmed_at is
  'Set by publish_track() when the uploader affirms they made or may share the track.';

-- The check constraints above cannot see the caller, so the path rules are
-- enforced with a fixed pattern: the first path segment must equal artist_id.
-- The same rule is applied to all three columns, so a track cannot reference
-- somebody else's folder.
--
-- [0-9a-fA-F] rather than [0-9a-f] on purpose: a uuid's text form is stored
-- verbatim, and an id inserted from the SQL editor may well be uppercase. The
-- browser always generates lowercase, but the constraint must not reject a
-- legitimate artist whose id was written in caps.
alter table public.tracks
  add constraint tracks_audio_path_shape check (
    audio_path ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/[0-9a-fA-F-]{36}\.(mp3|m4a)$'
    and split_part(audio_path, '/', 1) = artist_id::text
  );

alter table public.tracks
  add constraint tracks_cover_path_shape check (
    cover_path is null
    or (
      cover_path ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/[0-9a-fA-F-]{36}\.webp$'
      and split_part(cover_path, '/', 1) = artist_id::text
    )
  );

-- The thumbnail must live in the same folder as the full cover. The file name
-- is free: the browser generates both and nothing derives one from the other.
alter table public.tracks
  add constraint tracks_cover_thumb_shape check (
    cover_thumb_path is null
    or (
      cover_thumb_path ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/[0-9a-fA-F-]{36}\.webp$'
      and split_part(cover_thumb_path, '/', 1) = artist_id::text
    )
  );

-- Both or neither: the feed shows a thumbnail, Now Playing shows the full
-- cover, so half a pair is always a bug.
alter table public.tracks
  add constraint tracks_cover_pair check (
    (cover_path is null and cover_thumb_path is null)
    or (cover_path is not null and cover_thumb_path is not null)
  );

create index if not exists tracks_artist_idx on public.tracks (artist_id);
create index if not exists tracks_feed_idx
  on public.tracks (created_at desc)
  where status = 'published';

-- ---------------------------------------------------------------------------
-- Published-track limit
--
-- A trigger rather than a count inside publish_track(): the rule belongs to the
-- table, so it also holds for an admin insert done in the SQL editor.
--
-- It fires on INSERT and on UPDATE OF STATUS only, so an artist renaming a
-- track or swapping a cover does not re-count.
--
-- `id <> new.id` matters, and works on both arms: on INSERT the column default
-- has already produced new.id by the time a BEFORE trigger runs, so the row is
-- not yet in the table and the exclusion is a no-op; on UPDATE it stops a
-- reinstated track from counting itself.
--
-- The advisory lock on the artist id serialises concurrent publishes for the
-- same artist, so two simultaneous calls cannot both read "4 published" and
-- both insert. It is transaction-scoped, so the second call waits and then
-- sees the first one's row. hashtextextended(text, bigint) is the two-argument
-- form pg_advisory_xact_lock(bigint) needs; the artist id is text-formatted so
-- the hash input is stable across Postgres versions.
-- ---------------------------------------------------------------------------
create or replace function public.enforce_published_track_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  published_count int;
begin
  if new.status <> 'published' then
    return new;
  end if;

  perform pg_advisory_xact_lock(hashtextextended(new.artist_id::text, 0));

  select count(*)
    into published_count
    from public.tracks
   where artist_id = new.artist_id
     and status = 'published'
     and id <> new.id;

  if published_count >= 5 then
    raise exception 'track_limit_reached'
      using errcode = 'P0005',
            hint = 'Remove a published track before publishing another.';
  end if;

  return new;
end;
$$;

revoke all on function public.enforce_published_track_limit() from public;
revoke all on function public.enforce_published_track_limit() from anon, authenticated;

drop trigger if exists tracks_published_limit_trg on public.tracks;

create trigger tracks_published_limit_trg
  before insert or update of status on public.tracks
  for each row
  execute function public.enforce_published_track_limit();

-- ---------------------------------------------------------------------------
-- publish_track()
--
-- The only way a track row comes into existence. Everything the client claims
-- is checked against storage.objects rather than believed:
--
--   * the caller must be an artist;
--   * the rights checkbox must be affirmatively true;
--   * every path must be inside the caller's own folder and match the
--     expected extension;
--   * the objects must actually exist, in the right bucket;
--   * size_bytes and the audio mime type come from the storage metadata,
--     never from an argument;
--   * the published limit is enforced by the trigger above, under its own
--     advisory lock.
-- ---------------------------------------------------------------------------
create or replace function public.publish_track(
  p_title text,
  p_genre text,
  p_audio_path text,
  p_cover_path text,
  p_cover_thumb_path text,
  p_rights_confirmed boolean
)
returns public.tracks
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_metadata jsonb;
  v_size bigint;
  v_mimetype text;
  v_track public.tracks;
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = 'P0001';
  end if;

  if not public.is_artist() then
    raise exception 'not_an_artist'
      using errcode = 'P0002',
            hint = 'Ask an admin to add you to public.artists.';
  end if;

  if p_rights_confirmed is not true then
    raise exception 'rights_not_confirmed' using errcode = 'P0003';
  end if;

  -- The folder must be the caller's own id. This is the rule the storage
  -- policies also enforce; checking it here means a row can never point at an
  -- object the caller could not have uploaded.
  if p_audio_path is null
     or split_part(p_audio_path, '/', 1) <> v_uid::text then
    raise exception 'path_outside_artist_folder' using errcode = 'P0004';
  end if;

  if p_cover_path is not null
     and split_part(p_cover_path, '/', 1) <> v_uid::text then
    raise exception 'path_outside_artist_folder' using errcode = 'P0004';
  end if;

  if p_cover_thumb_path is not null
     and split_part(p_cover_thumb_path, '/', 1) <> v_uid::text then
    raise exception 'path_outside_artist_folder' using errcode = 'P0004';
  end if;

  -- Extensions here, because storage does not police file names. The case
  -- class is permissive on purpose — see the note on the path constraints.
  if p_audio_path !~ ('^' || v_uid::text || '/[0-9a-fA-F-]{36}\.(mp3|m4a)$') then
    raise exception 'bad_audio_path' using errcode = 'P0004';
  end if;

  if p_cover_path is not null
     and p_cover_path !~ ('^' || v_uid::text || '/[0-9a-fA-F-]{36}\.webp$') then
    raise exception 'bad_cover_path' using errcode = 'P0004';
  end if;

  if p_cover_thumb_path is not null
     and p_cover_thumb_path !~ ('^' || v_uid::text || '/[0-9a-fA-F-]{36}\.webp$') then
    raise exception 'bad_cover_path' using errcode = 'P0004';
  end if;

  if (p_cover_path is null) <> (p_cover_thumb_path is null) then
    raise exception 'cover_pair_incomplete' using errcode = 'P0004';
  end if;

  -- The object has to exist.
  --
  -- This function is SECURITY DEFINER, so it reads storage.objects with the
  -- owner's rights and storage RLS does NOT filter these selects. The folder
  -- check above is therefore load-bearing rather than belt-and-braces: without
  -- it, a definer function could confirm the existence of any object in either
  -- bucket by name. It runs first, on the raw argument, before this query.
  --
  -- Individual columns rather than `select * into <rowtype>`: FOUND is set by
  -- each select, so reading three objects in a row would let the last one
  -- decide the answer for all three.
  select o.metadata into v_metadata
    from storage.objects o
   where o.bucket_id = 'audio'
     and o.name = p_audio_path;

  if not found then
    raise exception 'audio_object_missing' using errcode = 'P0006';
  end if;

  -- Size and type come from what storage recorded.
  --
  -- Read the difference carefully, because it decides how much this check is
  -- worth:
  --
  --   size      is MEASURED by storage. It is a fact about the bytes that
  --             arrived, so this bound is real.
  --   mimetype  is DECLARED. It is whatever Content-Type the uploading client
  --             sent. Storage does not sniff the file, so this comparison
  --             proves only that the client claimed the right type.
  --
  -- That is why the upload code must always send an explicit contentType
  -- derived from the file extension, never File.type. The check here then
  -- rejects a misfiled upload (a .wav named .mp3 sent as audio/wav) but cannot
  -- detect a file that lies about its own format. Decodability is only known
  -- at playback.
  v_size := coalesce((v_metadata->>'size')::bigint, 0);
  v_mimetype := v_metadata->>'mimetype';

  if v_size <= 0 or v_size > 10485760 then
    raise exception 'audio_size_invalid'
      using errcode = 'P0007',
            hint = 'Keep the file under 10 MB.';
  end if;

  if v_mimetype is null or v_mimetype not in ('audio/mpeg', 'audio/mp4') then
    raise exception 'audio_type_invalid'
      using errcode = 'P0007',
            hint = 'Use an MP3 or M4A file.';
  end if;

  -- Covers are optional, but if one was passed both objects must be present
  -- and both must be WebP — the bucket allows nothing else, and this is the
  -- check that notices if that ever changes.
  if p_cover_path is not null then
    select o.metadata into v_metadata
      from storage.objects o
     where o.bucket_id = 'covers'
       and o.name = p_cover_path;

    if not found then
      raise exception 'cover_object_missing' using errcode = 'P0006';
    end if;

    if v_metadata->>'mimetype' is distinct from 'image/webp' then
      raise exception 'cover_type_invalid'
        using errcode = 'P0007',
              hint = 'Covers are re-encoded to WebP in the browser.';
    end if;

    select o.metadata into v_metadata
      from storage.objects o
     where o.bucket_id = 'covers'
       and o.name = p_cover_thumb_path;

    if not found then
      raise exception 'cover_object_missing' using errcode = 'P0006';
    end if;

    if v_metadata->>'mimetype' is distinct from 'image/webp' then
      raise exception 'cover_type_invalid'
        using errcode = 'P0007',
              hint = 'Covers are re-encoded to WebP in the browser.';
    end if;
  end if;

  insert into public.tracks (
    artist_id, title, genre,
    cover_path, cover_thumb_path, audio_path,
    size_bytes, rights_confirmed_at, status
  )
  values (
    v_uid, p_title, p_genre,
    p_cover_path, p_cover_thumb_path, p_audio_path,
    v_size, now(), 'published'
  )
  returning * into v_track;

  return v_track;
end;
$$;

comment on function public.publish_track(text, text, text, text, text, boolean) is
  'The only INSERT path for public.tracks. Verifies the storage objects, derives size_bytes and the audio type from storage metadata, and enforces the published limit.';

revoke all on function public.publish_track(text, text, text, text, text, boolean) from public;
revoke all on function public.publish_track(text, text, text, text, text, boolean) from anon;
grant execute on function public.publish_track(text, text, text, text, text, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- remove_my_track()
--
-- Takes an id, not an artist id: the caller is auth.uid() and the WHERE clause
-- carries the ownership test. A track id belonging to someone else matches no
-- row, so nothing changes and the caller learns nothing.
-- ---------------------------------------------------------------------------
create or replace function public.remove_my_track(p_track_id uuid)
returns public.tracks
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_track public.tracks;
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = 'P0001';
  end if;

  if not public.is_artist() then
    raise exception 'not_an_artist' using errcode = 'P0002';
  end if;

  update public.tracks
     set status = 'removed'
   where id = p_track_id
     and artist_id = v_uid
     and status = 'published'
  returning * into v_track;

  if not found then
    raise exception 'track_not_found' using errcode = 'P0008';
  end if;

  return v_track;
end;
$$;

comment on function public.remove_my_track(uuid) is
  'Sets status = removed on a track the caller owns. The only way status changes from a client.';

revoke all on function public.remove_my_track(uuid) from public;
revoke all on function public.remove_my_track(uuid) from anon;
grant execute on function public.remove_my_track(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------
alter table public.artists enable row level security;
alter table public.tracks enable row level security;

-- Artist names are campus-public: the feed cannot render a track otherwise.
drop policy if exists artists_select_members on public.artists;
create policy artists_select_members
  on public.artists
  for select
  to authenticated
  using (public.is_member());

drop policy if exists artists_update_own on public.artists;
create policy artists_update_own
  on public.artists
  for update
  to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- No INSERT or DELETE policy: artists are created by an admin in the SQL
-- editor, and removing an artist is a data decision, not a client action.

-- Members read published tracks; an artist additionally sees their own
-- removed ones, which is how the upload screen can show what was taken down.
drop policy if exists tracks_select_published on public.tracks;
create policy tracks_select_published
  on public.tracks
  for select
  to authenticated
  using (
    public.is_member()
    and (status = 'published' or artist_id = (select auth.uid()))
  );

-- No INSERT policy: publish_track() is the only writer.
-- No DELETE policy: removal is a status change.

-- The narrow edit the artist keeps: fix a typo, change the genre, swap the
-- cover. Not the title's ownership, not the paths' folder, not the status —
-- those are held by the column grants and the check constraints below.
drop policy if exists tracks_update_own on public.tracks;
create policy tracks_update_own
  on public.tracks
  for update
  to authenticated
  using (public.is_member() and artist_id = (select auth.uid()))
  with check (public.is_member() and artist_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Grants
--
-- Supabase grants ALL on new tables by default, so strip first. No INSERT on
-- tracks for anyone but the definer functions, no DELETE anywhere.
-- ---------------------------------------------------------------------------
revoke all on table public.artists from anon;
revoke all on table public.artists from authenticated;

grant select on public.artists to authenticated;
grant update (artist_name) on public.artists to authenticated;

revoke all on table public.tracks from anon;
revoke all on table public.tracks from authenticated;

grant select on public.tracks to authenticated;
grant update (title, genre, cover_path, cover_thumb_path)
  on public.tracks to authenticated;
