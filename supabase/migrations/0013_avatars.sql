-- M3c: profile photos.
--
-- One picture per person: a 512 px square WebP in a private bucket, keyed by
-- the owner's id. The path IS the permission model — <uid>/<uuid>.webp — so the
-- first segment alone decides who may write, and the row in profiles.photo_path
-- decides what to show. Nothing else has to be consulted for a write.
--
-- Why the bucket is private. A profile photo is a person, not artwork. It is
-- shown to its owner and to any member looking at an artist page, and to nobody
-- else until M4 adds matches. A public bucket would make every photo fetchable
-- by anyone who guessed a uuid, which is not a permission model.
--
-- Why a new column rather than photo_url. 0001 shipped photo_url for a URL and
-- 0006 closed it to clients; it was never used. It stays in place, unused and
-- ungranted, so this migration needs no destructive change. photo_path holds a
-- storage path, not a URL: it never reaches a client, and the server mints a
-- short-lived signed URL per request.

-- ---------------------------------------------------------------------------
-- Bucket
--
-- 1 MB and image/webp, enforced by storage itself. As with the audio bucket,
-- read the guarantees carefully: size is MEASURED, mimetype is DECLARED from
-- the Content-Type the client sent. The real control on type is procedural —
-- the browser re-encodes to WebP and always sends 'image/webp' explicitly —
-- and set_my_photo() re-checks both before recording the path.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 1048576, array['image/webp'])
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------------
-- profiles.photo_path
--
-- The shape constraint is the same defence-in-depth as tracks.audio_path: it
-- would still hold if set_my_photo() were ever bypassed. The equality half
-- matters more than the pattern — a path in someone else's folder is a valid
-- shape but the wrong owner.
--
-- No UPDATE grant on this column, ever. It is written only by set_my_photo()
-- and clear_my_photo(), both SECURITY DEFINER, so a client cannot point its
-- profile at a path it did not upload.
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists photo_path text;

alter table public.profiles
  drop constraint if exists profiles_photo_path_shape;

alter table public.profiles
  add constraint profiles_photo_path_shape check (
    photo_path is null
    or (
      photo_path ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/[0-9a-fA-F-]{36}\.webp$'
      and split_part(photo_path, '/', 1) = id::text
    )
  );

comment on column public.profiles.photo_path is
  'Storage path in the private avatars bucket, <owner id>/<uuid>.webp. Written only by set_my_photo()/clear_my_photo(); authenticated has no column privilege on it. Never sent to a client — the server mints a signed URL instead.';

comment on column public.profiles.photo_url is
  'Legacy, unused. Superseded by photo_path in 0013; update privilege was revoked in 0006 and nothing writes it. Kept so the migration is not destructive.';

-- ---------------------------------------------------------------------------
-- can_view_avatar()
--
-- One question: may the caller see the photo at <p_owner>/...?
--
--   * members only. A session that has not finished onboarding gets nothing,
--     including for an artist — the same gate every other read in the app uses;
--   * the owner, always — it is their own picture;
--   * anyone, if the owner has an artist row — an artist page is public to
--     members, so the photo on it is too.
--
-- A non-artist's photo is therefore visible only to themselves until M4 adds
-- the matched-pair case. That is deliberate, not an oversight: the profile
-- screen shows your own picture to you, and nobody else has a reason to see it
-- yet.
--
-- SECURITY DEFINER because it reads public.artists and public.profiles, whose
-- policies gate on is_member(); a policy that called this would otherwise
-- recurse.
-- ---------------------------------------------------------------------------
create or replace function public.can_view_avatar(p_owner uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    case
      -- First, so no later branch can be reached by a non-member. is_member()
      -- is SECURITY DEFINER and reads only the caller's own row.
      when not public.is_member() then false
      when p_owner is null then false
      when (select auth.uid()) = p_owner then true
      else exists (
        select 1 from public.artists a where a.id = p_owner
      )
      -- M4: OR the caller and p_owner are a matched pair, per
      -- profiles.photo_visibility. Insert that branch here and nowhere else;
      -- every reader of a photo goes through this function.
    end,
    false
  );
$$;

comment on function public.can_view_avatar(uuid) is
  'Whether the caller may see the photo owned by p_owner. Members only; then the owner always, and anyone for an artist. M4 adds the matched-pair case here.';

revoke all on function public.can_view_avatar(uuid) from public;
revoke all on function public.can_view_avatar(uuid) from anon;
grant execute on function public.can_view_avatar(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- storage.objects policies for 'avatars'
--
-- Three, and no UPDATE: a photo is immutable once uploaded. Replacing one means
-- uploading a new object under a new uuid and pointing photo_path at it, which
-- is also what makes the "delete the old object only after the new path is
-- recorded" sequence in the app safe.
-- ---------------------------------------------------------------------------

-- Write: members, own folder, .webp. The bucket already refuses anything but
-- WebP and anything over 1 MB; the extension check is here because storage does
-- not police file names.
drop policy if exists avatars_insert_own on storage.objects;
create policy avatars_insert_own
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'avatars'
    and public.is_member()
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and name ~ '\.webp$'
  );

-- Delete: own folder only. Used twice — cleaning up after a failed
-- set_my_photo(), and removing the previous picture after a successful replace.
drop policy if exists avatars_delete_own on storage.objects;
create policy avatars_delete_own
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'avatars'
    and public.is_member()
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- Read: whatever can_view_avatar() says about the folder owner.
--
-- The CASE guards the uuid cast. A folder name that is not a uuid would make
-- `::uuid` raise 22P02, and an error inside a policy is not a refusal — it
-- fails the whole statement. A malformed name must read as "no", so it is
-- mapped to null and can_view_avatar(null) returns false.
drop policy if exists avatars_read_visible on storage.objects;
create policy avatars_read_visible
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'avatars'
    and public.can_view_avatar(
      case
        when (storage.foldername(name))[1]
             ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
        then ((storage.foldername(name))[1])::uuid
        else null
      end
    )
  );

-- ---------------------------------------------------------------------------
-- set_my_photo()
--
-- The only way photo_path changes. The app uploads the object first, then calls
-- this; if this raises, the app deletes the object it just uploaded.
--
-- Everything is re-checked here rather than trusted from the client: the path
-- must be in the caller's own folder, the object must exist, and its recorded
-- size and type must both pass. The bucket enforces the same two limits, so
-- this is the layer that notices if the bucket config ever drifts.
--
-- Error codes are new (P0013–P0016) and deliberately avoid P0004, which is
-- ASSERT_FAILURE and is not caught by `exception when others`.
-- ---------------------------------------------------------------------------
create or replace function public.set_my_photo(p_path text)
returns void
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
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = 'P0001';
  end if;

  if not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0002';
  end if;

  -- Built from the caller's id, not compared afterwards: a path that merely
  -- contains their id somewhere is not their folder.
  if p_path is null
     or p_path !~ ('^' || v_uid::text || '/[0-9a-fA-F-]{36}\.webp$') then
    raise exception 'photo_path_invalid'
      using errcode = 'P0013',
            hint = 'Photos are stored as <your id>/<uuid>.webp.';
  end if;

  select o.metadata into v_metadata
    from storage.objects o
   where o.bucket_id = 'avatars'
     and o.name = p_path;

  if not found then
    raise exception 'photo_object_missing'
      using errcode = 'P0014',
            hint = 'Upload the photo before recording it.';
  end if;

  v_size := coalesce((v_metadata->>'size')::bigint, 0);
  v_mimetype := v_metadata->>'mimetype';

  -- size is measured by storage, so this bound is real. <= 0 also catches a
  -- missing metadata entry, which would otherwise slip through as "not too
  -- large".
  if v_size <= 0 or v_size > 1048576 then
    raise exception 'photo_size_invalid'
      using errcode = 'P0015',
            hint = 'Keep the photo under 1 MB.';
  end if;

  -- mimetype is declared, not sniffed. is distinct from, not <>, so a missing
  -- value is rejected rather than evaluating to null and passing.
  if v_mimetype is distinct from 'image/webp' then
    raise exception 'photo_type_invalid'
      using errcode = 'P0016',
            hint = 'Photos are re-encoded to WebP in the browser.';
  end if;

  update public.profiles
     set photo_path = p_path
   where id = v_uid;
end;
$$;

comment on function public.set_my_photo(text) is
  'Records an uploaded avatar. Verifies the path is in the caller''s folder, the object exists, and its recorded size and type are acceptable.';

revoke all on function public.set_my_photo(text) from public;
revoke all on function public.set_my_photo(text) from anon;
grant execute on function public.set_my_photo(text) to authenticated;

-- ---------------------------------------------------------------------------
-- clear_my_photo()
--
-- Only nulls the pointer. Deleting the object is the app's job, in that order:
-- if the object went first and this failed, the profile would point at a file
-- that no longer exists.
-- ---------------------------------------------------------------------------
create or replace function public.clear_my_photo()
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

  update public.profiles
     set photo_path = null
   where id = v_uid;
end;
$$;

comment on function public.clear_my_photo() is
  'Removes the recorded avatar path. The object is deleted separately by the app.';

revoke all on function public.clear_my_photo() from public;
revoke all on function public.clear_my_photo() from anon;
grant execute on function public.clear_my_photo() to authenticated;
