-- M3a: storage buckets and object policies.
--
-- Two buckets with different jobs:
--
--   covers  public read, 1 MB, image/webp only. Public because the feed shows
--           a thumbnail for every track and signing hundreds of URLs to render
--           a list is the wrong trade. Nothing here is sensitive: it is the
--           artwork the artist chose to publish.
--
--   audio   PRIVATE, 10 MB, audio/mpeg and audio/mp4 only. Never public. The
--           feed asks a route handler for a signed URL at play time.
--
-- The bucket limits are a first line of defence, not the last. Be precise
-- about what each one actually proves:
--
--   * size is MEASURED. Storage counts the bytes it received, so
--     file_size_limit and the size_bytes that publish_track() copies out of
--     storage.objects.metadata are facts, not claims.
--   * the mime type is DECLARED. It comes from the Content-Type header the
--     uploader's client sent, not from sniffing the bytes. A .wav renamed to
--     .mp3 and uploaded as audio/mpeg is stored as audio/mpeg. allowed_mime_types
--     is therefore a guard against accidents, not against a determined caller,
--     and the same is true of the mimetype check inside publish_track().
--
-- The real control on type is therefore procedural: the upload code must pass
-- an explicit contentType derived from the file extension (.mp3 -> audio/mpeg,
-- .m4a -> audio/mp4, covers -> image/webp) and never File.type, which the
-- browser takes from the OS association and which a caller controls anyway.
-- Playback is what finally proves the bytes are decodable.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('covers', 'covers', true, 1048576, array['image/webp']),
  ('audio',  'audio',  false, 10485760, array['audio/mpeg', 'audio/mp4'])
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------------
-- storage.objects policies
--
-- RLS is already enabled on storage.objects by Supabase. These policies add to
-- whatever else the project has; they are namespaced by bucket_id so they
-- cannot affect another bucket.
--
-- The folder rule is the whole point: (storage.foldername(name))[1] must equal
-- auth.uid(). Combined with the bucket policies below, an artist can only
-- write inside their own folder, and cannot write a name that escapes it —
-- storage rejects '..' segments itself.
-- ---------------------------------------------------------------------------

-- Covers: any member may read, because the feed is a list of them.
drop policy if exists covers_read_members on storage.objects;
create policy covers_read_members
  on storage.objects
  for select
  to authenticated
  using (bucket_id = 'covers' and public.is_member());

-- Upload: artists only, into their own folder. The bucket's allowed_mime_types
-- already restricts this to image/webp; the extension check is here because
-- storage does not police file names and publish_track() indexes by them.
drop policy if exists covers_insert_own on storage.objects;
create policy covers_insert_own
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'covers'
    and public.is_artist()
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and name ~ '\.webp$'
  );

-- No UPDATE policy on covers. Overwriting is closed for everyone, including
-- the owner: a cover is immutable once uploaded. Swapping artwork means
-- uploading a new object and pointing the track at it. Deletion is a separate,
-- narrow policy further down (cleanup after a rejected publish).

-- Audio: never public, read only through a signed URL.
--
-- This policy is what makes createSignedUrl() work: the route handler runs on
-- the member's own session, so the SELECT it needs is checked here.
--
-- It is deliberately narrower than "any member may read the whole bucket": the
-- object name must be the audio_path of a published track, or sit in the
-- caller's own folder (which is how an artist can still fetch a file they just
-- uploaded for a track that is not published yet, and how a cover can be
-- swapped). Without that clause a member could list the bucket and see every
-- filename — no audio, but a full inventory of who uploaded what and when.
drop policy if exists audio_read_members on storage.objects;
create policy audio_read_members
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'audio'
    and public.is_member()
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or exists (
        select 1
        from public.tracks t
        where t.audio_path = storage.objects.name
          and t.status = 'published'
      )
    )
  );

drop policy if exists audio_insert_own on storage.objects;
create policy audio_insert_own
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'audio'
    and public.is_artist()
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and name ~ '\.(mp3|m4a)$'
  );

-- No UPDATE policy on audio either. A failed publish deletes the objects it
-- just uploaded; that cleanup is the only deletion this bucket allows, and it
-- gets its own policy below.

-- ---------------------------------------------------------------------------
-- Artists may delete their own objects, in their own folder only.
--
-- Needed for one path: when publish_track() rejects an upload, the app deletes
-- the objects it just put in the bucket. Without this the cleanup silently
-- fails and orphans a file that will never be referenced.
--
-- Scoped by two independent tests — is_artist() and the folder — so it is not
-- a way to delete someone else's audio, and not a way for a non-artist to
-- delete their own leftover files either.
-- ---------------------------------------------------------------------------
drop policy if exists covers_delete_own on storage.objects;
create policy covers_delete_own
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'covers'
    and public.is_artist()
    and (storage.foldername(name))[1] = (select auth.uid())::text
    -- Never delete a cover a track still points at. Removal is a status
    -- change precisely so the artwork survives for the report/block flow in
    -- M4, and a delete here would also break tracks_update_own's promise that
    -- an artist may re-point cover_path later.
    and not exists (
      select 1
      from public.tracks t
      where t.cover_path = storage.objects.name
         or t.cover_thumb_path = storage.objects.name
    )
  );

drop policy if exists audio_delete_own on storage.objects;
create policy audio_delete_own
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'audio'
    and public.is_artist()
    and (storage.foldername(name))[1] = (select auth.uid())::text
    -- Never delete the audio of a live track, including a removed one: the
    -- row still exists, so the file still backs a record that may be
    -- reinstated or reported on. This is what keeps "failed publish cleanup"
    -- honest — cleanup can only remove objects no track references.
    and not exists (
      select 1
      from public.tracks t
      where t.audio_path = storage.objects.name
    )
  );

-- Still no UPDATE policy on either bucket: nobody overwrites anything,
-- including their own objects. A re-upload is always a new name.
