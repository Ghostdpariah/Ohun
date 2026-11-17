-- "Download my data" and "Delete my account", self-serve.
--
-- WRITTEN 2026-11-17. NOT APPLIED. For review. The app does not call anything
-- here yet: the Settings rows, the confirmation screen, the file download and the
-- storage clean-up are written after this is approved (docs/WORKFLOW.md), with
-- test 23 run against it first.
--
-- THREE FUNCTIONS, all members-only, all acting on the CALLER and on nobody else:
--
--   export_my_data()                 the caller's own rows as one JSON value
--   prepare_account_deletion(text)   step 1 of deleting: guards, and removes an
--                                    artist's track rows so their files can go
--   delete_my_account(text)          step 2: removes the auth user, which runs the
--                                    cascades
--
-- None takes a user id. Each reads auth.uid(), so there is no argument to point at
-- somebody else, and a signed-out caller has no uid and no grant.
--
-- ===========================================================================
-- 1. EXPORT: what is in it, and what is deliberately not
-- ===========================================================================
-- IN (all the caller's own): profile (name, their own email, handles, consent
-- dates, roles), taste (genres, intents), pinned songs, the photo slots (slot,
-- visibility, date: the pictures themselves are not in a JSON file), plays,
-- saves, follows, ambient taps, app events, every decision they made
-- (pass or say-hi, with the date), their connections, their blocks, the reports
-- they filed, their artist page and tracks if they are an artist, and their
-- artist applications.
--
-- OTHER PEOPLE appear in exactly two places, and as a DISPLAY NAME and a date
-- only, never an id, an email, a handle, a photo or anything about them:
--   * connections: the people they are mutually matched with
--   * blocks: the people they blocked, 'A member' where that person never chose a
--     name (the rule my_blocks() already uses, because an unchosen name was derived
--     from an email address)
-- Decisions are the caller's own judgements, so they carry the decision and the
-- date but NOT who it was about. A pass on somebody is not exported as a name.
-- Artist and track names in plays, saves and follows are the public names printed
-- on the music, and appear because "what I listened to" is meaningless without them.
-- Reports carry the item type, the reason, the date and the status. NOT the
-- free-text details, NOT who or what was reported, and not what a manager did.
--
-- THE THREE LONG LISTS (plays, ambient taps, app events) are capped at the newest
-- 5000 rows each, and say so: each section reports its `total` beside the rows it
-- `included`, so a file that was cut says it was cut. Everything else is small.
--
-- NOT IN IT, on purpose: the caller's own invite-link slug and counts (those are
-- the campaign's numbers), other people's anything, moderation notes, and the files.
--
-- ===========================================================================
-- 2. DELETION: the order, and why it is two functions
-- ===========================================================================
-- The app has no service_role key, so a delete runs as the member. That decides
-- the order, because of two facts in the storage policies:
--
--   * Files can only be deleted through the Storage API (a delete from
--     storage.objects in SQL is refused by Supabase's own trigger), and the API
--     runs as the member, under their policies.
--   * audio_delete_own and covers_delete_own (0010) REFUSE to delete a file a
--     track row still points at, and require is_artist(), which needs the artists
--     row. So an artist's files can only go AFTER their track rows are gone and
--     BEFORE their artist row is.
--
-- So the app does this, in this order:
--   a. prepare_account_deletion('DELETE')   the guards (below), then, for an
--      artist, their tracks are deleted. The artists row is kept on purpose.
--   b. the app removes every file in the member's own folder in the three buckets
--      (avatars, audio, covers) through the Storage API, listing each folder so a
--      leftover from a failed publish goes too.
--   c. delete_my_account('DELETE')   the guards again, then the auth user.
--
-- THE GAP TO KNOW ABOUT. If (b) or (c) fails after (a), an artist has lost their
-- tracks and still has an account. It is the member's own account, they confirmed
-- they wanted it gone, and every step is safe to run again; the app says exactly
-- that. The reverse order (account first, files after) is not possible: once the
-- auth user is gone there is no session left to authorise the file delete.
-- delete_my_account() on its own, without (a) and (b), still works and is safe for
-- the database: the cascades remove the rows. It would leave the member's files
-- behind in storage, which is why the app always does (a) and (b) first.
--
-- READ THIS BEFORE APPLYING (one read-only query, nothing changes). On some
-- projects storage.objects.owner is a foreign key to auth.users with no cascade.
-- If it is there, step (c) fails with 23503 while ANY file the member owns remains.
--     select conname, pg_get_constraintdef(oid)
--       from pg_constraint
--      where conrelid = 'storage.objects'::regclass and contype = 'f';
-- Read the result:
--   * no row mentions auth.users: nothing to do.
--   * a row mentions auth.users: do NOT alter Supabase's storage schema (it is
--     managed by Supabase and its own migrations may put the constraint back). The
--     order above already avoids the problem, because step (b) deletes the files
--     through the Storage API first, which deletes the rows the key points at. So
--     the app must prove step (b) finished before it calls step (c): after removing,
--     it lists each of the three folders again and refuses to call
--     delete_my_account() while anything is left, with "try again". That check is
--     built either way; the FK only makes it load-bearing. To see what a given
--     member still owns (read-only, as the owner in the SQL editor):
--       select bucket_id, name from storage.objects where owner = 'THEIR-USER-ID';
--
-- THE TYPED CONFIRMATION is a value, like accept_terms() takes its checkbox:
-- both destructive functions require p_confirm to be exactly DELETE (surrounding
-- spaces ignored, capitals required) and raise confirmation_required (P0071)
-- otherwise, so the screen's check is repeated by the database.
--
-- ===========================================================================
-- 3. WHAT IS REMOVED, in the order the foreign keys do it
-- ===========================================================================
-- Deleting the auth user deletes the profile (0001), and from the profile, by
-- ON DELETE CASCADE:
--   * their taste is on the profile row; pinned_songs, profile_photos,
--     track_plays, saved_tracks, artist_follows, ambient_taps, app_events
--   * match_decisions and match_offers, BOTH directions: what they decided about
--     others AND what others decided about them. A connection they were in stops
--     existing for the other person, who sees it vanish from their connections.
--   * blocks they made AND blocks made of them
--   * CLOSED reports filed ABOUT them or about their tracks, reversed takedowns
--     of their tracks or photos, and their suspension history. An OPEN report about
--     them, or a takedown still in force, blocks the deletion altogether (section
--     4), so none of those is ever cascaded away while it matters.
--   * NOT the reports they FILED: those stay, unattributed (section 6).
--   * their artist application(s)
--   * if an artist: the artists row, and from it every track. From each track:
--     other people's plays, saves and ambient taps of it and any report or
--     takedown of it. Everybody who saved or followed this artist loses those
--     rows: the track disappears from their saved list and the follower count
--     drops.
-- Left in place, by ON DELETE SET NULL, with the person's id blanked: the member
-- whose invite brought them in (profiles.invited_by), the manager fields on links,
-- reports and suspensions that name them as the one who acted (closed_by,
-- suspended_by, lifted_by, taken_down_by, reversed_by, decided_by), and the link
-- through which THEY joined (nothing about it changes).
-- And two things SET NULL would leave behind that this function removes itself,
-- before the delete, because they would otherwise become orphans nobody can ever
-- manage:
--   * their member link and their artist link (referral_links.owner_id is SET
--     NULL, and 0034's header says these are never deleted by a manager). People
--     who joined through them keep their account; they lose the attribution
--     (profiles.referred_by_link is SET NULL), which is the same as it is today
--     for any deleted link.
--   * invite codes they made that nobody used, which would otherwise stay
--     redeemable with no owner. A code somebody already used stays, owner blanked.
-- Campaign links are never owned by a person and are untouched.
--
-- ===========================================================================
-- 4. DELETING WHILE UNDER MODERATION IS REFUSED
-- ===========================================================================
-- reports.subject_id, reports.track_id and takedowns.owner_id cascade, so without
-- a guard a member who is under report, or whose track was taken down, could delete
-- their account and take that record with them, then join again through another
-- link with the same email. So the shared guard refuses, in BOTH steps, when:
--   * there is an OPEN report about the caller. reports.subject_id is the person
--     for a person report, the owner for a track report, and a photo report is a
--     person report with the reason inappropriate_photos, so this one test covers
--     the person, every one of their tracks and every one of their photos; or
--   * a takedown of their content is still IN FORCE (takedowns.owner_id is the
--     caller and reversed_at is null).
-- It raises account_under_review (P0072). A report that was dismissed or actioned
-- no longer blocks, and neither does a takedown that was reversed.
-- The app's sentence (written with the UI) says: the account can't be deleted
-- right now because it is under review; to request deletion, reply to our email or
-- send it through Settings, Report a problem, and an admin will handle it.
--
-- A SUSPENDED member never gets this far: is_member() is false for them, so every
-- function here raises not_a_member (P0031) first. The suspended screen carries one
-- line for them: "To request account deletion, reply to the suspension email."
--
-- WHAT THIS DOES NOT COVER. Closed reports about a person (dismissed or actioned)
-- and their reversed takedowns are removed with them, as before. A report filed in
-- the instant between the guard and the delete is a race this does not close; the
-- delete would cascade it. The consequences are small and the window is one
-- statement wide.

-- ===========================================================================
-- 5. THE LAST ADMIN
-- ===========================================================================
-- An admin cannot delete themselves if they are the only one: last_admin (P0044),
-- the code and sentence set_admin() already has, raised by BOTH steps. The admin
-- rows are locked (FOR UPDATE) before they are counted, so two admins deleting at
-- the same moment cannot both pass and leave the campus with none. The way out is
-- the existing one: make somebody else an admin at /admin/team first.
-- A manager (not admin) has no such rule and is not asked.
--
-- ===========================================================================
-- 6. THE REPORTS THEY FILED STAY, UNATTRIBUTED
-- ===========================================================================
-- reports.reporter_id was NOT NULL with ON DELETE CASCADE (0030). A reporter who
-- deleted their account would have taken their reports out of the queue, and a
-- manager part-way through a case would lose it. This migration makes the column
-- nullable and the foreign key ON DELETE SET NULL, so the report stays, open or
-- closed, with no reporter. This is the first column of 0030 that 0036 changes.
--
-- What else reads reporter_id, checked against 0030 and every later migration:
--   * file_report() reads it to find the caller's own open report (`reporter_id =
--     v_me`): a null never equals anybody, so it is unaffected.
--   * the unique index reports_one_open_per_item (reporter_id, item_type, item)
--     WHERE open: Postgres treats nulls as distinct in a unique index, so two
--     reports that lost their reporters never collide with each other. They are two
--     different people's reports and still count as two in the queue.
--   * the CHECK reports_not_self (reporter_id <> subject_id): a null makes the
--     comparison unknown, and a CHECK passes on unknown.
--   * export_my_data() reads it for the caller's own reports (`= v_me`).
--   * no manager function returns it, and none joins to it: test 16 asserts the
--     queue never exposes a reporter, and that stays true.
-- Test 23 files a report, deletes the reporter, and checks the report is still
-- open with a null reporter.
--
-- ERROR CODES. P0071 confirmation_required and P0072 account_under_review are new
-- here (0035 uses P0069, P0070). It reuses not_a_member (P0031) and last_admin
-- (P0044).

begin;

create schema if not exists private;

-- ---------------------------------------------------------------------------
-- reports.reporter_id: nullable, and SET NULL instead of CASCADE (section 6).
-- The constraint is the one 0030 created, under the name Postgres gave it.
-- ---------------------------------------------------------------------------
alter table public.reports
  alter column reporter_id drop not null;

alter table public.reports
  drop constraint if exists reports_reporter_id_fkey;

alter table public.reports
  add constraint reports_reporter_id_fkey
  foreign key (reporter_id) references public.profiles (id) on delete set null;

comment on column public.reports.reporter_id is
  'Who filed it, or null once that person deleted their account (the report stays). NEVER returned by any function and never shown to a manager (docs/DECISIONS.md, Safety (M5) ruling 4).';

-- ---------------------------------------------------------------------------
-- The one guard both deletion steps share. Not callable by any client.
-- ---------------------------------------------------------------------------
create or replace function private.assert_account_deletable(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Lock every admin row first. In READ COMMITTED the count below is a new
  -- statement and sees whatever a concurrent deletion committed while this waited.
  perform 1
    from public.profiles p
   where p.is_admin
     for update;

  if exists (
       select 1
         from public.profiles p
        where p.id = p_user
          and p.is_admin
     )
     and (select count(*) from public.profiles p where p.is_admin) <= 1
  then
    raise exception 'last_admin' using errcode = 'P0044';
  end if;

  -- Under moderation (section 4): an open report about the person, their tracks
  -- or their photos (all three are reports.subject_id), or a takedown of their
  -- content that has not been reversed.
  if exists (
       select 1
         from public.reports r
        where r.subject_id = p_user
          and r.status = 'open'
     )
     or exists (
       select 1
         from public.takedowns t
        where t.owner_id = p_user
          and t.reversed_at is null
     )
  then
    raise exception 'account_under_review' using errcode = 'P0072';
  end if;
end;
$$;

comment on function private.assert_account_deletable(uuid) is
  'Raises last_admin (P0044) if p_user is the only admin, and account_under_review (P0072) if there is an open report about them or a takedown of their content in force. Shared by prepare_account_deletion() and delete_my_account(). No grants.';

revoke all on function private.assert_account_deletable(uuid) from public;
revoke all on function private.assert_account_deletable(uuid) from anon, authenticated;

-- ---------------------------------------------------------------------------
-- export_my_data()
-- ---------------------------------------------------------------------------
create or replace function public.export_my_data()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_cap constant integer := 5000;
  v_out jsonb;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  select jsonb_build_object(
    'about',
      'Your own data from Ohun. Other people appear only as a display name, for people you are connected with or have blocked, and never with an email, handle, photo or id. The pictures and audio files are not in this file.',
    'exported_at', now(),

    'profile', (
      select jsonb_build_object(
        'display_name', p.display_name,
        'display_name_chosen', p.display_name_set,
        'email', u.email,
        'joined_at', p.created_at,
        'whatsapp', p.whatsapp,
        'instagram', p.instagram,
        'terms_accepted_at', p.terms_accepted_at,
        'terms_version', p.terms_version,
        'age_confirmed_at', p.age_confirmed_at,
        'is_artist', exists (select 1 from public.artists a where a.id = p.id),
        'is_manager', p.is_manager,
        'is_admin', p.is_admin
      )
        from public.profiles p
        join auth.users u on u.id = p.id
       where p.id = v_me
    ),

    'taste', (
      select jsonb_build_object(
        'genres', to_jsonb(p.genres),
        'intents', to_jsonb(p.intents)
      )
        from public.profiles p
       where p.id = v_me
    ),

    'pinned_songs', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'position', s.position,
          'title', s.title,
          'artist', s.artist,
          'source', s.source,
          'source_id', s.source_id
        )
        order by s.position
      )
        from public.pinned_songs s
       where s.user_id = v_me
    ), '[]'::jsonb),

    'photos', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'slot', f.position,
          'visibility', f.visibility,
          'added_at', f.created_at
        )
        order by f.position
      )
        from public.profile_photos f
       where f.user_id = v_me
    ), '[]'::jsonb),

    'plays', jsonb_build_object(
      'total', (select count(*) from public.track_plays x where x.user_id = v_me),
      'included', (
        select count(*)
          from (
            select 1
              from public.track_plays x
             where x.user_id = v_me
             limit v_cap
          ) c
      ),
      'newest_first', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'track', t.title,
            'artist', a.artist_name,
            'played_at', r.played_at
          )
          order by r.played_at desc, r.id desc
        )
          from (
            select x.id, x.track_id, x.played_at
              from public.track_plays x
             where x.user_id = v_me
             order by x.played_at desc, x.id desc
             limit v_cap
          ) r
          join public.tracks t on t.id = r.track_id
          join public.artists a on a.id = t.artist_id
      ), '[]'::jsonb)
    ),

    'saves', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'track', t.title,
          'artist', a.artist_name,
          'saved_at', sv.created_at
        )
        order by sv.created_at desc
      )
        from public.saved_tracks sv
        join public.tracks t on t.id = sv.track_id
        join public.artists a on a.id = t.artist_id
       where sv.user_id = v_me
    ), '[]'::jsonb),

    'follows', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'artist', a.artist_name,
          'followed_at', fo.created_at
        )
        order by fo.created_at desc
      )
        from public.artist_follows fo
        join public.artists a on a.id = fo.artist_id
       where fo.user_id = v_me
    ), '[]'::jsonb),

    'ambient_taps', jsonb_build_object(
      'total', (select count(*) from public.ambient_taps x where x.user_id = v_me),
      'included', (
        select count(*)
          from (
            select 1
              from public.ambient_taps x
             where x.user_id = v_me
             limit v_cap
          ) c
      ),
      'newest_first', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'track', t.title,
            'artist', a.artist_name,
            'day', r.tap_day
          )
          order by r.created_at desc, r.id desc
        )
          from (
            select x.id, x.track_id, x.tap_day, x.created_at
              from public.ambient_taps x
             where x.user_id = v_me
             order by x.created_at desc, x.id desc
             limit v_cap
          ) r
          join public.tracks t on t.id = r.track_id
          join public.artists a on a.id = t.artist_id
      ), '[]'::jsonb)
    ),

    'app_events', jsonb_build_object(
      'total', (select count(*) from public.app_events x where x.user_id = v_me),
      'included', (
        select count(*)
          from (
            select 1
              from public.app_events x
             where x.user_id = v_me
             limit v_cap
          ) c
      ),
      'newest_first', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'name', r.name,
            'detail', r.detail,
            'day', r.event_day
          )
          order by r.created_at desc, r.id desc
        )
          from (
            select x.id, x.name, x.detail, x.event_day, x.created_at
              from public.app_events x
             where x.user_id = v_me
             order by x.created_at desc, x.id desc
             limit v_cap
          ) r
      ), '[]'::jsonb)
    ),

    -- What they decided, and when. NOT about whom.
    'decisions', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'decision', d.decision,
          'decided_at', d.created_at
        )
        order by d.created_at desc, d.id desc
      )
        from public.match_decisions d
       where d.viewer_id = v_me
    ), '[]'::jsonb),

    -- Mutual say-hi, as my_connections() decides it. A display name and a date.
    'connections', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'display_name',
            case when cp.display_name_set then cp.display_name else 'A member' end,
          'connected_at', greatest(mine.created_at, theirs.created_at)
        )
        order by greatest(mine.created_at, theirs.created_at) desc, mine.id desc
      )
        from public.match_decisions mine
        join public.match_decisions theirs
          on theirs.viewer_id = mine.candidate_id
         and theirs.candidate_id = mine.viewer_id
         and theirs.decision = 'hi'
        join public.profiles cp on cp.id = mine.candidate_id
       where mine.viewer_id = v_me
         and mine.decision = 'hi'
    ), '[]'::jsonb),

    -- Blocks they made, active and lifted. A display name and dates.
    'blocks', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'display_name',
            case when bp.display_name_set then bp.display_name else 'A member' end,
          'blocked_at', b.created_at,
          'lifted_at', b.unblocked_at
        )
        order by b.created_at desc, b.id desc
      )
        from public.blocks b
        join public.profiles bp on bp.id = b.blocked_id
       where b.blocker_id = v_me
    ), '[]'::jsonb),

    -- Reports they filed: the reason, and nothing about whom or what.
    'reports', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'about', rp.item_type,
          'reason', rp.reason,
          'filed_at', rp.created_at,
          'status', rp.status
        )
        order by rp.created_at desc, rp.id desc
      )
        from public.reports rp
       where rp.reporter_id = v_me
    ), '[]'::jsonb),

    -- Null when they are not an artist.
    'artist', (
      select jsonb_build_object(
        'artist_name', ar.artist_name,
        'since', ar.created_at,
        'tracks', coalesce((
          select jsonb_agg(
            jsonb_build_object(
              'title', t.title,
              'genre', t.genre,
              'status', t.status,
              'published_at', t.created_at
            )
            order by t.created_at, t.id
          )
            from public.tracks t
           where t.artist_id = ar.id
        ), '[]'::jsonb)
      )
        from public.artists ar
       where ar.id = v_me
    ),

    'artist_applications', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'artist_name', ap.artist_name,
          'status', ap.status,
          'applied_at', ap.created_at,
          'decided_at', ap.decided_at
        )
        order by ap.created_at desc, ap.id desc
      )
        from public.artist_applications ap
       where ap.user_id = v_me
    ), '[]'::jsonb)
  )
  into v_out;

  return v_out;
end;
$$;

comment on function public.export_my_data() is
  'Members only. The caller''s own rows as one JSON value. Other people appear only as a display name (connections, blocks), never an id, email, handle or photo; decisions carry no identity; reports carry the reason only. Takes no argument.';

revoke all on function public.export_my_data() from public;
revoke all on function public.export_my_data() from anon;
grant execute on function public.export_my_data() to authenticated;

-- ---------------------------------------------------------------------------
-- prepare_account_deletion(p_confirm)
--
-- Step 1. Raises before it changes anything if the caller is not allowed to go.
-- For an artist it then deletes their TRACK rows (and, through them, other
-- people's plays, saves and taps of those tracks, and any report or takedown of
-- them), so the storage policies will let the files go. The artists row is NOT
-- touched: is_artist() needs it, and the audio and covers delete policies need
-- is_artist(). Safe to run twice.
-- ---------------------------------------------------------------------------
create or replace function public.prepare_account_deletion(p_confirm text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  if btrim(coalesce(p_confirm, '')) <> 'DELETE' then
    raise exception 'confirmation_required' using errcode = 'P0071';
  end if;

  perform private.assert_account_deletable(v_me);

  delete from public.tracks t
   where t.artist_id = v_me;
end;
$$;

comment on function public.prepare_account_deletion(text) is
  'Members only. Step 1 of deleting an account: P0071 confirmation_required unless p_confirm is DELETE, P0044 last_admin for the only admin, P0072 account_under_review while a report about them is open or a takedown of theirs is in force, then deletes the caller''s track rows (an artist) so their audio and covers can be removed through the Storage API. Keeps the artists row. Safe to repeat.';

revoke all on function public.prepare_account_deletion(text) from public;
revoke all on function public.prepare_account_deletion(text) from anon;
grant execute on function public.prepare_account_deletion(text) to authenticated;

-- ---------------------------------------------------------------------------
-- delete_my_account(p_confirm)
--
-- Step 2. The same guards, then the two things SET NULL would orphan, then the
-- auth user, whose deletion runs every cascade listed in the header.
--
-- A SECURITY DEFINER function deleting the caller's own auth.users row is the
-- standard Supabase way to let a member delete themselves without a service key:
-- the function's owner can write to auth.users, the caller cannot, and the only
-- row it can name is auth.uid().
--
-- The caller's access token stays cryptographically valid until it expires (up
-- to an hour), but it names a user that no longer exists, so is_member() is false
-- and every function refuses; the app signs them out straight after anyway.
-- ---------------------------------------------------------------------------
create or replace function public.delete_my_account(p_confirm text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  if btrim(coalesce(p_confirm, '')) <> 'DELETE' then
    raise exception 'confirmation_required' using errcode = 'P0071';
  end if;

  perform private.assert_account_deletable(v_me);

  -- Their own links would be left owner-less by ON DELETE SET NULL, and nothing
  -- can ever delete a member or artist link afterwards.
  delete from public.referral_links l
   where l.owner_id = v_me
     and l.kind in ('member', 'artist');

  -- A code nobody used would stay redeemable with no owner.
  delete from public.invites i
   where i.created_by = v_me
     and i.used_by is null;

  delete from auth.users u
   where u.id = v_me;

  if not found then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;
end;
$$;

comment on function public.delete_my_account(text) is
  'Members only. Step 2: P0071 confirmation_required unless p_confirm is DELETE, P0044 last_admin for the only admin, P0072 account_under_review while a report about them is open or a takedown of theirs is in force, deletes the caller''s own member and artist links and unused invite codes, then their auth user, which cascades to everything else. Takes no id: it can only name auth.uid().';

revoke all on function public.delete_my_account(text) from public;
revoke all on function public.delete_my_account(text) from anon;
grant execute on function public.delete_my_account(text) to authenticated;

commit;
