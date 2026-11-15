-- 0030_reports_takedowns_suspension.sql
--
-- M5 landing 3: reports, takedowns and suspension.
--
-- WHAT THIS DOES
--
--   1. REPORTS. A member reports a person or a track, with a reason, and may
--      block at the same time, in one call. A report about a person's photos is
--      a person report with the reason 'inappropriate_photos': there is no
--      separate photo report. One OPEN report per reporter per item. The
--      reporter is stored and is returned by NOTHING: only an admin, in SQL,
--      can read it.
--   2. TAKEDOWNS. A manager takes down a reported track (status 'taken_down') or
--      one photo of a reported person (visibility 'taken_down'), through that
--      open report and no other way. Only an admin reverses it. The owner cannot
--      change a taken-down item.
--   3. SUSPENSION. A manager suspends a reported person; only an admin lifts it.
--      A suspended member is invisible everywhere and can do nothing: is_member()
--      is false for them, and so is every gate built on it. Nothing is deleted,
--      so lifting restores everything.
--
-- WHAT IT REPLACES, and why each is here (the audit that found them is in
-- docs/STATUS.md):
--
--   is_member(), is_artist(), is_manager(), is_admin()
--       A suspended member is none of them. is_artist() did NOT ask is_member()
--       before, so publish_track(), remove_my_track() and the audio and covers
--       storage policies would have kept working for a suspended artist.
--   private.is_hidden_from_me()
--       The ONE place suspension hides a member from everyone else. Every filter
--       added in 0029 calls it, so no call site changes.
--   can_view_photo(), the tracks read policy
--       A manager reaches a reported person's Everyone and Matches-only photos,
--       and a reported track, THROUGH AN OPEN REPORT and never by browsing.
--   my_matches(), match_detail()
--       The artists two members both follow are read as the owner, so a
--       suspended artist would still be named as a shared interest. Filtered.
--   set_photo_slot(), clear_photo_slot(), set_photo_visibility()
--       Refuse to touch a slot that holds a taken-down photo.
--   referral_link_status(), redeem_referral()
--       A link whose OWNER is suspended is 'closed' / refused like an inactive
--       link. The link's own `active` flag is not touched.
--   profiles_update_own, tracks_update_own, avatars_delete_own
--       A suspended member cannot edit their profile; a taken-down track cannot
--       be edited; a taken-down photo's file cannot be deleted from under it.
--
-- NEW CLOSED LISTS, each in the places it has to be (docs/SECURITY.md lesson):
--   tracks.status               published | removed | taken_down
--   profile_photos.visibility   everyone | matches | hidden | taken_down
--   reports.reason              per item type, in the CHECK and in file_report()
--   Any app copy of these (src/lib/tracks/queries.ts, the studio filters, the
--   photo types) is the NEXT landing and is not touched here.
--
-- Error codes. P0053 to P0065 are taken here; P0066 is the next free code.
-- P0005, P0010 and P0037 stay retired. Never P0004. Existing codes reused:
-- P0026 manager_only, P0027 admin_only, P0031 not_a_member, P0044 last_admin.
--
--   P0053 report_target_not_found   P0060 takedown_not_found
--   P0054 cannot_report_self        P0061 already_suspended
--   P0055 report_details_required   P0062 not_suspended
--   P0056 no_open_report            P0063 demote_first
--   P0057 report_about_you          P0064 cannot_suspend_self
--   P0058 track_not_takedownable    P0065 photo_taken_down
--   P0059 photo_not_takedownable    22023 bad source, reason, outcome, length
--
-- WHAT IS NOT DONE HERE, on purpose:
--   * redeem_invite() and the old invite codes. 0002's codes belong to no link,
--     and the ruling covers referral links only.
--   * A cached match_offers.reason that already names a suspended artist ("You
--     both follow X") is shown until that offer expires, at most 24 hours. The
--     stored string cannot be recomputed on read. match_detail(), which draws
--     the expanded card, is filtered at once.
--   * Emails. The functions that act return the OWNER's address and the item's
--     name, the way decide_application() returns an applicant's, and the app
--     sends the mail. They never return, and never name, a reporter.
--
-- Wrapped in begin/commit. This touches two CHECK constraints, four policies and
-- functions that every screen depends on, so a failure part-way must leave none
-- of it applied. If it errors mid-run, `rollback;` before anything else.
--
-- No 42P13 risk: every replaced function keeps its signature and return type.

begin;

-- ---------------------------------------------------------------------------
-- Suspension state
--
-- profiles.suspended_at is the fact; public.suspensions is the history. BOTH are
-- written by private.write_suspension() and nowhere else, in the caller's own
-- transaction, so they cannot disagree.
--
-- The column is selectable by its owner (profiles_select_own, which the proxy
-- reads to send a suspended member to /suspended) and is NOT in any column
-- grant, so no client can write it.
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists suspended_at timestamptz;

comment on column public.profiles.suspended_at is
  'Null for an active member; the time of the suspension otherwise. Written only by private.write_suspension(), through suspend_member() and lift_suspension(). Never client-writable: it is in no column grant. A suspended member is not is_member(), is hidden from everyone else, and still counts toward the member cap.';

create index if not exists profiles_suspended_idx
  on public.profiles (suspended_at)
  where suspended_at is not null;

create table if not exists public.suspensions (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.profiles (id) on delete cascade,
  suspended_at timestamptz not null default now(),
  suspended_by uuid references public.profiles (id) on delete set null,
  lifted_at timestamptz,
  lifted_by uuid references public.profiles (id) on delete set null,
  constraint suspensions_lift_after_suspend
    check (lifted_at is null or lifted_at >= suspended_at)
);

comment on table public.suspensions is
  'History of suspensions. One row per suspension, lifted by setting lifted_at; never deleted. At most one ACTIVE row per member. Written only by private.write_suspension(). No client grants.';

create unique index if not exists suspensions_one_active_per_member
  on public.suspensions (member_id)
  where lifted_at is null;

alter table public.suspensions enable row level security;

revoke all on public.suspensions from public;
revoke all on public.suspensions from anon, authenticated;

-- ---------------------------------------------------------------------------
-- reports
--
-- item_type is 'person' or 'track'. A person report names a profile
-- (subject_id); a track report names a track and, redundantly, the track's
-- artist as subject_id, so "who is this about" is one column for both.
--
-- A report about somebody's PHOTOS is a person report with the reason
-- 'inappropriate_photos'. The manager sees the person's photos through the open
-- report and takes one down; there is no per-photo report.
--
-- The reporter is stored in reporter_id and is never returned by any function.
-- No client grants.
-- ---------------------------------------------------------------------------
create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  item_type text not null,
  subject_id uuid not null references public.profiles (id) on delete cascade,
  track_id uuid references public.tracks (id) on delete cascade,
  reason text not null,
  details text,
  status text not null default 'open',
  created_at timestamptz not null default now(),
  closed_at timestamptz,
  closed_by uuid references public.profiles (id) on delete set null,
  constraint reports_item_type_known
    check (item_type in ('person', 'track')),
  constraint reports_status_known
    check (status in ('open', 'dismissed', 'actioned')),
  constraint reports_track_shape
    check ((item_type = 'track') = (track_id is not null)),
  constraint reports_closed_shape
    check ((status = 'open') = (closed_at is null)),
  constraint reports_not_self
    check (reporter_id <> subject_id),
  constraint reports_reason_known
    check (
      (item_type = 'person' and reason in (
         'impersonation', 'harassment', 'inappropriate_photos',
         'under_18', 'spam_scam', 'other'))
      or
      (item_type = 'track' and reason in (
         'not_their_music', 'hateful', 'spam', 'other'))
    ),
  constraint reports_details_length
    check (details is null or char_length(details) <= 500),
  -- "Something else" is the one reason that cannot stand alone.
  constraint reports_other_needs_details
    check (reason <> 'other' or (details is not null and btrim(details) <> ''))
);

comment on table public.reports is
  'Member reports of a person or a track. reporter_id is stored and returned by nothing: only an admin, in SQL, can read it. One OPEN report per reporter per item. Closed, never deleted. No client grants: file_report() is the only writer, and the manager functions the only readers.';
comment on column public.reports.reporter_id is
  'Who filed it. NEVER returned by any function and never shown to a manager (docs/DECISIONS.md, Safety (M5) ruling 4).';
comment on column public.reports.subject_id is
  'The person reported, or the artist who owns the reported track.';

-- One open report per reporter per item. coalesce() folds the two item shapes
-- into one id, so a person and a track can never collide.
create unique index if not exists reports_one_open_per_item
  on public.reports (reporter_id, item_type, (coalesce(track_id, subject_id)))
  where status = 'open';

create index if not exists reports_open_subject_idx
  on public.reports (subject_id)
  where status = 'open';

create index if not exists reports_open_track_idx
  on public.reports (track_id)
  where status = 'open' and track_id is not null;

alter table public.reports enable row level security;

revoke all on public.reports from public;
revoke all on public.reports from anon, authenticated;

-- ---------------------------------------------------------------------------
-- takedowns
--
-- One row per takedown, kept for ever. snapshot_path is the storage path of the
-- thing taken down (a track's audio, a photo's file) as it was; previous_value
-- is what a reversal restores (a track's status, a photo's visibility).
-- ---------------------------------------------------------------------------
create table if not exists public.takedowns (
  id uuid primary key default gen_random_uuid(),
  item_type text not null,
  track_id uuid references public.tracks (id) on delete cascade,
  photo_id uuid references public.profile_photos (id) on delete cascade,
  owner_id uuid not null references public.profiles (id) on delete cascade,
  snapshot_path text not null,
  previous_value text not null,
  taken_down_by uuid references public.profiles (id) on delete set null,
  taken_down_at timestamptz not null default now(),
  reversed_at timestamptz,
  reversed_by uuid references public.profiles (id) on delete set null,
  constraint takedowns_item_type_known
    check (item_type in ('track', 'photo')),
  constraint takedowns_item_shape
    check (
      (item_type = 'track' and track_id is not null and photo_id is null)
      or (item_type = 'photo' and photo_id is not null and track_id is null)
    ),
  constraint takedowns_reverse_after_takedown
    check (reversed_at is null or reversed_at >= taken_down_at)
);

comment on table public.takedowns is
  'Every takedown of a track or a photo: the item, a snapshot of its path, what it was before, who acted and when. Reversed by setting reversed_at; never deleted. No client grants.';

create unique index if not exists takedowns_one_active_per_item
  on public.takedowns ((coalesce(track_id, photo_id)))
  where reversed_at is null;

alter table public.takedowns enable row level security;

revoke all on public.takedowns from public;
revoke all on public.takedowns from anon, authenticated;

-- ---------------------------------------------------------------------------
-- The two closed lists, widened
-- ---------------------------------------------------------------------------
alter table public.tracks
  drop constraint if exists tracks_status_known;
alter table public.tracks
  add constraint tracks_status_known
  check (status in ('published', 'removed', 'taken_down'));

alter table public.profile_photos
  drop constraint if exists profile_photos_visibility_known;
alter table public.profile_photos
  add constraint profile_photos_visibility_known
  check (visibility in ('everyone', 'matches', 'hidden', 'taken_down'));

comment on column public.profile_photos.visibility is
  'everyone | matches | hidden | taken_down. Defaults to everyone for NEW rows. taken_down is set only by take_down_photo() and cleared only by reverse_takedown(); the owner cannot change a slot that holds one.';

-- ---------------------------------------------------------------------------
-- The role helpers. A suspended member is none of them.
--
-- is_member() is "has a profile AND is not suspended". Every policy and
-- function that already gates on it now refuses a suspended member with no
-- further change.
-- ---------------------------------------------------------------------------
create or replace function public.is_member()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles
    where id = auth.uid()
      and suspended_at is null
  );
$$;

comment on function public.is_member() is
  'True when the caller has a profile row and is not suspended. Use in every table policy.';

-- is_artist() did not ask is_member() before. publish_track(), remove_my_track()
-- and the audio and covers storage policies gate on it ALONE, so without this a
-- suspended artist could keep publishing. Still granted to anon, for the reason
-- 0009 gives: storage evaluates its insert policies for every role.
create or replace function public.is_artist()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_member()
     and exists (
       select 1
       from public.artists
       where id = (select auth.uid())
     );
$$;

comment on function public.is_artist() is
  'True when the caller is an unsuspended member with a public.artists row. Used by RLS, publish_track() and the storage policies.';

create or replace function public.is_manager()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.profiles p
     where p.id = (select auth.uid())
       and p.suspended_at is null
       and (p.is_manager or p.is_admin)
  );
$$;

comment on function public.is_manager() is
  'True for an unsuspended manager or admin. SECURITY DEFINER because profiles RLS would hide the row from the caller.';

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.profiles p
     where p.id = (select auth.uid())
       and p.suspended_at is null
       and p.is_admin
  );
$$;

comment on function public.is_admin() is
  'True for an unsuspended admin. SECURITY DEFINER because profiles RLS would hide the row from the caller.';

-- ---------------------------------------------------------------------------
-- The private helpers
-- ---------------------------------------------------------------------------

-- Suspension, added to the ONE helper every 0029 filter calls. A suspended
-- member is hidden from everybody else, and (as before) never from themselves.
create or replace function private.is_hidden_from_me(p_subject uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_subject is not null
     and p_subject is distinct from (select auth.uid())
     and (
       private.is_blocked_pair((select auth.uid()), p_subject)
       or exists (
         select 1
           from public.profiles sp
          where sp.id = p_subject
            and sp.suspended_at is not null
       )
     );
$$;

-- Is there an open report on this track. Called by the tracks read policy, which
-- runs with the CALLER's privileges and so needs a function that can read
-- reports: hence a grant, and hence it answers only a boolean.
create or replace function private.has_open_report_on_track(p_track_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.reports r
     where r.track_id = p_track_id
       and r.status = 'open'
  );
$$;

-- Is the file at this storage path a taken-down photo. Called by the avatars
-- delete policy, for the same reason.
create or replace function private.photo_taken_down(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.profile_photos pp
     where pp.path = p_name
       and pp.visibility = 'taken_down'
  );
$$;

-- THE one writer of suspension state. It changes profiles.suspended_at and the
-- suspensions history together, in the caller's transaction. suspend_member()
-- and lift_suspension() check who may act and then call it; nothing else
-- touches either. Raises, rather than quietly doing nothing, when the state is
-- not what the caller believed, so a race between two managers is a refusal and
-- not a duplicate history row.
create or replace function private.write_suspension(
  p_subject uuid,
  p_by uuid,
  p_suspend boolean
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if p_suspend then
    update public.profiles p
       set suspended_at = now()
     where p.id = p_subject
       and p.suspended_at is null;

    if not found then
      raise exception 'already_suspended' using errcode = 'P0061';
    end if;

    insert into public.suspensions (member_id, suspended_by)
    values (p_subject, p_by);
  else
    update public.profiles p
       set suspended_at = null
     where p.id = p_subject
       and p.suspended_at is not null;

    if not found then
      raise exception 'not_suspended' using errcode = 'P0062';
    end if;

    update public.suspensions s
       set lifted_at = now(),
           lifted_by = p_by
     where s.member_id = p_subject
       and s.lifted_at is null;
  end if;
end;
$$;

revoke all on function private.has_open_report_on_track(uuid) from public;
revoke all on function private.has_open_report_on_track(uuid) from anon;
revoke all on function private.photo_taken_down(text) from public;
revoke all on function private.photo_taken_down(text) from anon;
revoke all on function private.write_suspension(uuid, uuid, boolean) from public;
revoke all on function private.write_suspension(uuid, uuid, boolean) from anon;

-- Only the two the POLICIES call get a grant. write_suspension() is reached
-- only from SECURITY DEFINER functions, so it has none: calling it directly is
-- refused, which is what keeps it the only writer.
grant execute on function private.has_open_report_on_track(uuid) to authenticated;
grant execute on function private.photo_taken_down(text) to authenticated;

-- ---------------------------------------------------------------------------
-- file_report()
--
-- One door for four entry points. Three are the block handles of 0029, because
-- a client never holds a person's id: 'offer' (match_offers.id, the caller's
-- own), 'connection' (match_decisions.id, the caller's own hi) and 'artist' (the
-- artist id). The fourth, 'track', is a track id, which is public.
--
-- The first three file a PERSON report; 'track' files a TRACK report.
--
-- p_also_block does what the design's "Also block" checkbox does, in the same
-- transaction: for a person it is block_member() with the same handle, and for a
-- track it blocks the track's artist. One call, so the report and the block
-- cannot half-happen.
--
-- Anything the caller cannot see is "not found", the same answer as an invented
-- id: an offer that is not theirs, a track that is not published, a person who
-- is blocked from them or suspended.
--
-- Idempotent: reporting the same item again while the first report is open
-- returns the first report's id and changes nothing, so a double tap is safe.
-- Returns the report id, never a person id.
-- ---------------------------------------------------------------------------
create or replace function public.file_report(
  p_source text,
  p_ref uuid,
  p_reason text,
  p_details text default null,
  p_also_block boolean default false
)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_type text;
  v_subject uuid;
  v_track uuid;
  v_details text;
  v_report uuid;
  v_block_source text;
  v_block_ref uuid;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  if p_source is null
     or p_source not in ('offer', 'connection', 'artist', 'track') then
    raise exception 'invalid_report_source'
      using errcode = '22023',
            hint = 'p_source must be offer, connection, artist or track.';
  end if;

  v_type := case when p_source = 'track' then 'track' else 'person' end;

  -- The reason is checked against the list for THIS kind of item, before
  -- anything is read. The same lists are the CHECK on public.reports.
  if v_type = 'person' then
    if p_reason is null or p_reason not in (
         'impersonation', 'harassment', 'inappropriate_photos',
         'under_18', 'spam_scam', 'other') then
      raise exception 'invalid_report_reason'
        using errcode = '22023',
              hint = 'Not a reason for reporting a person.';
    end if;
  else
    if p_reason is null or p_reason not in (
         'not_their_music', 'hateful', 'spam', 'other') then
      raise exception 'invalid_report_reason'
        using errcode = '22023',
              hint = 'Not a reason for reporting a track.';
    end if;
  end if;

  -- Trimmed, control characters other than a newline and a tab dropped, and an
  -- empty box is no text at all.
  v_details := nullif(
    btrim(
      regexp_replace(
        coalesce(p_details, ''),
        '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]',
        '',
        'g'
      )
    ),
    ''
  );

  if v_details is not null and char_length(v_details) > 500 then
    raise exception 'report_details_too_long'
      using errcode = '22023',
            hint = 'At most 500 characters.';
  end if;

  if p_reason = 'other' and v_details is null then
    raise exception 'report_details_required'
      using errcode = 'P0055';
  end if;

  -- ---- who or what is being reported --------------------------------------
  if p_source = 'track' then
    select t.id, t.artist_id
      into v_track, v_subject
      from public.tracks t
     where t.id = p_ref
       and t.status = 'published';

    v_block_source := 'artist';
    v_block_ref := v_subject;
  else
    v_subject := case p_source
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

    v_block_source := p_source;
    v_block_ref := p_ref;
  end if;

  if v_subject is null or private.is_hidden_from_me(v_subject) then
    raise exception 'report_target_not_found'
      using errcode = 'P0053';
  end if;

  if v_subject = v_me then
    raise exception 'cannot_report_self'
      using errcode = 'P0054';
  end if;

  -- ---- the report, once ---------------------------------------------------
  perform pg_advisory_xact_lock(
    hashtextextended(v_me::text || ':' || coalesce(v_track, v_subject)::text, 7)
  );

  select r.id
    into v_report
    from public.reports r
   where r.reporter_id = v_me
     and r.item_type = v_type
     and coalesce(r.track_id, r.subject_id) = coalesce(v_track, v_subject)
     and r.status = 'open';

  if v_report is null then
    insert into public.reports
      (reporter_id, item_type, subject_id, track_id, reason, details)
    values
      (v_me, v_type, v_subject, v_track, p_reason, v_details)
    returning id into v_report;
  end if;

  if p_also_block is true then
    perform public.block_member(v_block_source, v_block_ref);
  end if;

  return v_report;
end;
$$;

comment on function public.file_report(text, uuid, text, text, boolean) is
  'Reports a person (from an offer, a connection or an artist page) or a track, with a reason and optional text, and blocks at the same time when asked. Photos are reported as a person with the reason inappropriate_photos. One open report per reporter per item: a repeat returns the first. Returns the report id. Unknown or invisible target P0053, self P0054, "something else" with no text P0055, bad source, reason or length 22023.';

revoke all on function public.file_report(text, uuid, text, text, boolean) from public;
revoke all on function public.file_report(text, uuid, text, text, boolean) from anon;
grant execute on function public.file_report(text, uuid, text, text, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- admin_reports_queue()
--
-- The queue, grouped by ITEM, with a count. 'open' is every item with at least
-- one open report, counting only the open ones. 'closed' is every item with no
-- open report left, newest first.
--
-- A manager gets ids here, which no member ever does: the manager screens act on
-- an item and need something to name it. What a manager NEVER gets, from this or
-- any other function, is who reported: there is no reporter column anywhere in
-- the output, and test 16 asserts it against the catalog.
--
-- about_me marks an item that is about the caller, which they cannot act on.
-- ---------------------------------------------------------------------------
create or replace function public.admin_reports_queue(p_view text default 'open')
returns table (
  item_type text,
  subject_id uuid,
  track_id uuid,
  label text,
  owner_name text,
  track_genre text,
  track_status text,
  cover_thumb_path text,
  report_count integer,
  reasons jsonb,
  details jsonb,
  first_reported_at timestamptz,
  last_reported_at timestamptz,
  closed_at timestamptz,
  outcome text,
  about_me boolean,
  subject_suspended boolean,
  takedown_id uuid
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

  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  if p_view is null or p_view not in ('open', 'closed') then
    raise exception 'invalid_report_view'
      using errcode = '22023',
            hint = 'p_view must be open or closed.';
  end if;

  return query
  with scoped as (
    select r.*
      from public.reports r
     where (p_view = 'open' and r.status = 'open')
        or (
          p_view = 'closed'
          and r.status <> 'open'
          and not exists (
            select 1
              from public.reports o
             where o.item_type = r.item_type
               and o.subject_id = r.subject_id
               and o.track_id is not distinct from r.track_id
               and o.status = 'open'
          )
        )
  ),
  grouped as (
    select s.item_type as g_type,
           s.subject_id as g_subject,
           s.track_id as g_track,
           count(*)::integer as g_count,
           min(s.created_at) as g_first,
           max(s.created_at) as g_last,
           max(s.closed_at) as g_closed
      from scoped s
     group by s.item_type, s.subject_id, s.track_id
  )
  select g.g_type,
         g.g_subject,
         g.g_track,
         case
           when g.g_type = 'track' then t.title
           when p.display_name_set then p.display_name
           else 'A member'
         end,
         case when g.g_type = 'track' then a.artist_name end,
         case when g.g_type = 'track' then t.genre end,
         case when g.g_type = 'track' then t.status end,
         case when g.g_type = 'track' then t.cover_thumb_path end,
         g.g_count,
         coalesce((
           select jsonb_agg(
                    jsonb_build_object('reason', x.reason, 'count', x.c)
                    order by x.c desc, x.reason
                  )
             from (
               select s.reason, count(*)::integer as c
                 from scoped s
                where s.item_type = g.g_type
                  and s.subject_id = g.g_subject
                  and s.track_id is not distinct from g.g_track
                group by s.reason
             ) x
         ), '[]'::jsonb),
         coalesce((
           select jsonb_agg(d.details order by d.created_at desc)
             from (
               select s.details, s.created_at
                 from scoped s
                where s.item_type = g.g_type
                  and s.subject_id = g.g_subject
                  and s.track_id is not distinct from g.g_track
                  and s.details is not null
                order by s.created_at desc
                limit 10
             ) d
         ), '[]'::jsonb),
         g.g_first,
         g.g_last,
         case when p_view = 'closed' then g.g_closed end,
         case
           when p_view = 'closed' then (
             select s.status
               from scoped s
              where s.item_type = g.g_type
                and s.subject_id = g.g_subject
                and s.track_id is not distinct from g.g_track
              order by s.closed_at desc nulls last
              limit 1
           )
         end,
         g.g_subject = v_me,
         p.suspended_at is not null,
         (
           select td.id
             from public.takedowns td
            where td.track_id = g.g_track
              and td.reversed_at is null
         )
    from grouped g
    join public.profiles p on p.id = g.g_subject
    left join public.tracks t on t.id = g.g_track
    left join public.artists a on a.id = g.g_subject
   order by
     case when p_view = 'closed' then g.g_closed end desc nulls last,
     g.g_count desc,
     g.g_last desc
   limit 200;
end;
$$;

comment on function public.admin_reports_queue(text) is
  'Managers and admins. Reports grouped by item with a count, the reasons, and any text written (never who wrote it). p_view is open or closed. Contains no reporter column.';

revoke all on function public.admin_reports_queue(text) from public;
revoke all on function public.admin_reports_queue(text) from anon;
grant execute on function public.admin_reports_queue(text) to authenticated;

-- ---------------------------------------------------------------------------
-- report_person_photos()
--
-- The photos a manager may look at for a reported person: Everyone and
-- Matches-only, never Hidden. A photo already taken down is listed with a null
-- path, so the screen can say so and has nothing to load.
--
-- Only THROUGH AN OPEN REPORT about that person, never by browsing, and never
-- about oneself. The paths it returns are signed by the app, and can_view_photo()
-- (replaced below) is what lets the storage read through.
-- ---------------------------------------------------------------------------
create or replace function public.report_person_photos(p_subject uuid)
returns table (
  photo_id uuid,
  slot integer,
  visibility text,
  path text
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

  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  if p_subject is null
     or not exists (
       select 1
         from public.reports r
        where r.item_type = 'person'
          and r.subject_id = p_subject
          and r.status = 'open'
     ) then
    raise exception 'no_open_report' using errcode = 'P0056';
  end if;

  if p_subject = v_me then
    raise exception 'report_about_you' using errcode = 'P0057';
  end if;

  return query
  select pp.id,
         pp.position,
         pp.visibility,
         case when pp.visibility = 'taken_down' then null else pp.path end
    from public.profile_photos pp
   where pp.user_id = p_subject
     and pp.visibility in ('everyone', 'matches', 'taken_down')
   order by pp.position;
end;
$$;

comment on function public.report_person_photos(uuid) is
  'Managers and admins, for a person with an open report and never oneself. Their Everyone and Matches-only photos, and any already taken down (path null). Never Hidden ones.';

revoke all on function public.report_person_photos(uuid) from public;
revoke all on function public.report_person_photos(uuid) from anon;
grant execute on function public.report_person_photos(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- take_down_track()
--
-- Through an open report on THAT track, never about the manager's own music.
-- Records the takedown and closes every open report on the track as 'actioned',
-- in one transaction. Returns what the caller needs to tell the OWNER, and
-- nothing about who reported.
-- ---------------------------------------------------------------------------
create or replace function public.take_down_track(p_track_id uuid)
returns table (
  owner_email text,
  owner_name text,
  item_label text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_track public.tracks%rowtype;
begin
  v_me := (select auth.uid());

  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  select t.*
    into v_track
    from public.tracks t
   where t.id = p_track_id
     for update;

  -- A track that does not exist and a track with no open report are the same
  -- answer: a manager reaches a track only through a report.
  if v_track.id is null
     or not exists (
       select 1
         from public.reports r
        where r.track_id = v_track.id
          and r.status = 'open'
     ) then
    raise exception 'no_open_report' using errcode = 'P0056';
  end if;

  if v_track.artist_id = v_me then
    raise exception 'report_about_you' using errcode = 'P0057';
  end if;

  if v_track.status <> 'published' then
    raise exception 'track_not_takedownable' using errcode = 'P0058';
  end if;

  update public.tracks t
     set status = 'taken_down'
   where t.id = v_track.id;

  insert into public.takedowns
    (item_type, track_id, owner_id, snapshot_path, previous_value, taken_down_by)
  values
    ('track', v_track.id, v_track.artist_id, v_track.audio_path, v_track.status, v_me);

  update public.reports r
     set status = 'actioned',
         closed_at = now(),
         closed_by = v_me
   where r.track_id = v_track.id
     and r.status = 'open';

  return query
  select u.email::text, a.artist_name, v_track.title
    from public.artists a
    left join auth.users u on u.id = a.id
   where a.id = v_track.artist_id;
end;
$$;

comment on function public.take_down_track(uuid) is
  'Managers and admins, through an open report on this track and never their own. Sets the track to taken_down, records the takedown, and closes its open reports as actioned. Returns the owner''s address, name and the track title; never the reporter. No open report P0056, own track P0057, not published P0058.';

revoke all on function public.take_down_track(uuid) from public;
revoke all on function public.take_down_track(uuid) from anon;
grant execute on function public.take_down_track(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- take_down_photo()
--
-- One photo of a person with an open report. Only an Everyone or Matches-only
-- photo can be taken down: a Hidden one is not something a manager can see, so
-- it is not something they can act on. The report stays OPEN, because there may
-- be more than one photo to take down; close_reports() or suspend_member()
-- ends it.
-- ---------------------------------------------------------------------------
create or replace function public.take_down_photo(p_photo_id uuid)
returns table (
  owner_email text,
  owner_name text,
  item_label text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_photo public.profile_photos%rowtype;
begin
  v_me := (select auth.uid());

  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  select pp.*
    into v_photo
    from public.profile_photos pp
   where pp.id = p_photo_id
     for update;

  if v_photo.id is null
     or not exists (
       select 1
         from public.reports r
        where r.item_type = 'person'
          and r.subject_id = v_photo.user_id
          and r.status = 'open'
     ) then
    raise exception 'no_open_report' using errcode = 'P0056';
  end if;

  if v_photo.user_id = v_me then
    raise exception 'report_about_you' using errcode = 'P0057';
  end if;

  if v_photo.visibility not in ('everyone', 'matches') then
    raise exception 'photo_not_takedownable' using errcode = 'P0059';
  end if;

  update public.profile_photos pp
     set visibility = 'taken_down'
   where pp.id = v_photo.id;

  insert into public.takedowns
    (item_type, photo_id, owner_id, snapshot_path, previous_value, taken_down_by)
  values
    ('photo', v_photo.id, v_photo.user_id, v_photo.path, v_photo.visibility, v_me);

  return query
  select u.email::text, p.display_name, 'photo ' || v_photo.position::text
    from public.profiles p
    left join auth.users u on u.id = p.id
   where p.id = v_photo.user_id;
end;
$$;

comment on function public.take_down_photo(uuid) is
  'Managers and admins, through an open report on the photo''s owner and never their own. Everyone and Matches-only photos only. Records the takedown and leaves the report open. Returns the owner''s address, name and "photo N"; never the reporter. No open report P0056, own photo P0057, hidden or already down P0059.';

revoke all on function public.take_down_photo(uuid) from public;
revoke all on function public.take_down_photo(uuid) from anon;
grant execute on function public.take_down_photo(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- close_reports()
--
-- Dismiss (nothing was wrong) or finish (the manager acted, for example after
-- taking down photos) every open report on one item. p_item_id is the person's
-- id for 'person' and the track's id for 'track', exactly as the queue returns
-- them. Never about oneself.
-- ---------------------------------------------------------------------------
create or replace function public.close_reports(
  p_item_type text,
  p_item_id uuid,
  p_outcome text default 'dismissed'
)
returns integer
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_subject uuid;
  v_closed integer;
begin
  v_me := (select auth.uid());

  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  if p_item_type is null or p_item_type not in ('person', 'track') then
    raise exception 'invalid_report_item'
      using errcode = '22023',
            hint = 'p_item_type must be person or track.';
  end if;

  if p_outcome is null or p_outcome not in ('dismissed', 'actioned') then
    raise exception 'invalid_report_outcome'
      using errcode = '22023',
            hint = 'p_outcome must be dismissed or actioned.';
  end if;

  select r.subject_id
    into v_subject
    from public.reports r
   where r.item_type = p_item_type
     and coalesce(r.track_id, r.subject_id) = p_item_id
     and r.status = 'open'
   limit 1;

  if v_subject is null then
    raise exception 'no_open_report' using errcode = 'P0056';
  end if;

  if v_subject = v_me then
    raise exception 'report_about_you' using errcode = 'P0057';
  end if;

  update public.reports r
     set status = p_outcome,
         closed_at = now(),
         closed_by = v_me
   where r.item_type = p_item_type
     and coalesce(r.track_id, r.subject_id) = p_item_id
     and r.status = 'open';

  get diagnostics v_closed = row_count;

  return v_closed;
end;
$$;

comment on function public.close_reports(text, uuid, text) is
  'Managers and admins. Closes every open report on one item as dismissed or actioned and returns how many. Never about oneself (P0057); nothing open P0056.';

revoke all on function public.close_reports(text, uuid, text) from public;
revoke all on function public.close_reports(text, uuid, text) from anon;
grant execute on function public.close_reports(text, uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- suspend_member() and lift_suspension()
--
-- Managers suspend, and only through an open report about that person: the queue
-- is the only way in. Only an admin lifts.
--
-- Who can be suspended, in the order it is checked:
--   * not oneself (P0064);
--   * a person with an open report (P0056);
--   * the last active admin never (P0044, the same refusal set_admin() gives);
--   * a manager or an admin only after an admin has demoted them (P0063);
--   * not somebody already suspended (P0061).
--
-- Both end in private.write_suspension(), the one writer of profiles.suspended_at
-- and public.suspensions, so the fact and its history are one transaction.
-- Suspending also closes every open PERSON report on them as 'actioned'.
-- ---------------------------------------------------------------------------
create or replace function public.suspend_member(p_subject uuid)
returns table (
  owner_email text,
  owner_name text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_is_manager boolean;
  v_is_admin boolean;
  v_name text;
begin
  v_me := (select auth.uid());

  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  if p_subject is not distinct from v_me then
    raise exception 'cannot_suspend_self' using errcode = 'P0064';
  end if;

  if p_subject is null
     or not exists (
       select 1
         from public.reports r
        where r.item_type = 'person'
          and r.subject_id = p_subject
          and r.status = 'open'
     ) then
    raise exception 'no_open_report' using errcode = 'P0056';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('suspend:' || p_subject::text, 6));

  select p.is_manager, p.is_admin, p.display_name
    into v_is_manager, v_is_admin, v_name
    from public.profiles p
   where p.id = p_subject
     for update;

  if v_is_admin
     and not exists (
       select 1
         from public.profiles o
        where o.is_admin
          and o.id <> p_subject
          and o.suspended_at is null
     ) then
    raise exception 'last_admin' using errcode = 'P0044';
  end if;

  if v_is_manager or v_is_admin then
    raise exception 'demote_first'
      using errcode = 'P0063',
            hint = 'An admin has to remove the role before this member can be suspended.';
  end if;

  perform private.write_suspension(p_subject, v_me, true);

  update public.reports r
     set status = 'actioned',
         closed_at = now(),
         closed_by = v_me
   where r.item_type = 'person'
     and r.subject_id = p_subject
     and r.status = 'open';

  return query
  select u.email::text, v_name
    from auth.users u
   where u.id = p_subject;
end;
$$;

comment on function public.suspend_member(uuid) is
  'Managers and admins, through an open person report. Suspends the member, records the history in the same transaction and closes their open person reports as actioned. Refuses oneself (P0064), no open report (P0056), the last admin (P0044), a manager or admin who has not been demoted (P0063) and somebody already suspended (P0061). Returns the member''s address and name for the notice; never the reporter.';

revoke all on function public.suspend_member(uuid) from public;
revoke all on function public.suspend_member(uuid) from anon;
grant execute on function public.suspend_member(uuid) to authenticated;

create or replace function public.lift_suspension(p_subject uuid)
returns table (
  owner_email text,
  owner_name text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_name text;
begin
  v_me := (select auth.uid());

  if not public.is_admin() then
    raise exception 'admin_only' using errcode = 'P0027';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('suspend:' || coalesce(p_subject::text, ''), 6));

  select p.display_name
    into v_name
    from public.profiles p
   where p.id = p_subject
     and p.suspended_at is not null
     for update;

  if not found then
    raise exception 'not_suspended' using errcode = 'P0062';
  end if;

  perform private.write_suspension(p_subject, v_me, false);

  return query
  select u.email::text, v_name
    from auth.users u
   where u.id = p_subject;
end;
$$;

comment on function public.lift_suspension(uuid) is
  'Admins only. Lifts a suspension and records it in the history in the same transaction. Somebody who is not suspended P0062. Returns the member''s address and name for the notice.';

revoke all on function public.lift_suspension(uuid) from public;
revoke all on function public.lift_suspension(uuid) from anon;
grant execute on function public.lift_suspension(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- reverse_takedown(), admin_takedowns() and admin_suspended_members()
--
-- Admin only, and the only doors to either list. A reversal restores what the
-- takedown recorded: a track's previous status, a photo's previous visibility.
-- ---------------------------------------------------------------------------
create or replace function public.reverse_takedown(p_takedown_id uuid)
returns table (
  owner_email text,
  owner_name text,
  item_label text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_td public.takedowns%rowtype;
  v_label text;
  v_name text;
begin
  v_me := (select auth.uid());

  if not public.is_admin() then
    raise exception 'admin_only' using errcode = 'P0027';
  end if;

  select td.*
    into v_td
    from public.takedowns td
   where td.id = p_takedown_id
     and td.reversed_at is null
     for update;

  if v_td.id is null then
    raise exception 'takedown_not_found' using errcode = 'P0060';
  end if;

  if v_td.item_type = 'track' then
    update public.tracks t
       set status = v_td.previous_value
     where t.id = v_td.track_id
       and t.status = 'taken_down';

    select t.title, a.artist_name
      into v_label, v_name
      from public.tracks t
      join public.artists a on a.id = t.artist_id
     where t.id = v_td.track_id;
  else
    update public.profile_photos pp
       set visibility = v_td.previous_value
     where pp.id = v_td.photo_id
       and pp.visibility = 'taken_down';

    select 'photo ' || pp.position::text, p.display_name
      into v_label, v_name
      from public.profile_photos pp
      join public.profiles p on p.id = pp.user_id
     where pp.id = v_td.photo_id;
  end if;

  update public.takedowns td
     set reversed_at = now(),
         reversed_by = v_me
   where td.id = v_td.id;

  return query
  select u.email::text, v_name, v_label
    from auth.users u
   where u.id = v_td.owner_id;
end;
$$;

comment on function public.reverse_takedown(uuid) is
  'Admins only. Restores a track''s previous status or a photo''s previous visibility and marks the takedown reversed. Unknown or already reversed P0060. Returns the owner''s address, name and the item for the notice.';

revoke all on function public.reverse_takedown(uuid) from public;
revoke all on function public.reverse_takedown(uuid) from anon;
grant execute on function public.reverse_takedown(uuid) to authenticated;

create or replace function public.admin_takedowns()
returns table (
  takedown_id uuid,
  item_type text,
  owner_name text,
  item_label text,
  taken_down_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'admin_only' using errcode = 'P0027';
  end if;

  return query
  select td.id,
         td.item_type,
         p.display_name,
         case
           when td.item_type = 'track' then t.title
           else 'photo ' || pp.position::text
         end,
         td.taken_down_at
    from public.takedowns td
    join public.profiles p on p.id = td.owner_id
    left join public.tracks t on t.id = td.track_id
    left join public.profile_photos pp on pp.id = td.photo_id
   where td.reversed_at is null
   order by td.taken_down_at desc
   limit 200;
end;
$$;

comment on function public.admin_takedowns() is
  'Admins only. Takedowns that have not been reversed, newest first, for the reverse button. Returns no reporter.';

revoke all on function public.admin_takedowns() from public;
revoke all on function public.admin_takedowns() from anon;
grant execute on function public.admin_takedowns() to authenticated;

create or replace function public.admin_suspended_members()
returns table (
  member_id uuid,
  display_name text,
  suspended_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'admin_only' using errcode = 'P0027';
  end if;

  return query
  select p.id, p.display_name, p.suspended_at
    from public.profiles p
   where p.suspended_at is not null
   order by p.suspended_at desc
   limit 200;
end;
$$;

comment on function public.admin_suspended_members() is
  'Admins only. Members who are suspended now, newest first, for the lift button.';

revoke all on function public.admin_suspended_members() from public;
revoke all on function public.admin_suspended_members() from anon;
grant execute on function public.admin_suspended_members() to authenticated;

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

  -- 0030. A manager looking at a REPORTED person: their Everyone and
  -- Matches-only photos, and only while an open person report names them. This
  -- sits before the blocked-pair test on purpose: a manager who once blocked
  -- this person must still be able to review them, and a suspended person is
  -- hidden from everybody else by that very test. It never reaches a Hidden or
  -- taken-down photo, and never one's own report (a manager's own folder is
  -- the owner branch below). The CASE keeps the uuid cast from running on a
  -- name that is not one: an error inside a policy is not a refusal. The CASE is
  -- parenthesised on purpose: plpgsql ends an IF condition at the first THEN
  -- outside parentheses, so a bare CASE ... THEN would cut the condition short.
  if v_me <> v_owner
     and public.is_manager()
     and exists (
       select 1
         from public.reports r
        where r.item_type = 'person'
          and r.subject_id = v_owner
          and r.status = 'open'
     )
     and (case
           when v_second ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
             then exists (
               select 1
                 from public.profile_photos pp
                where pp.id = v_second::uuid
                  and pp.user_id = v_owner
                  and pp.visibility in ('everyone', 'matches')
             )
           else false
         end)
  then
    return true;
  end if;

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
  'Whether the caller may see the object at p_path. Members only; never for a blocked pair, in either direction (0029); the owner for anything in their own folder; everybody else where the row says everyone, or where it says matches AND the two have exchanged a mutual hi and have never had a block. M5 adds suspension in the helper, not here. 0030: a manager also sees a reported person''s Everyone and Matches-only photos while an open person report names them, and nobody but the owner sees a taken-down one.';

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
         -- 0030: a suspended artist is not a shared interest. Follows survive a
         -- suspension (it deletes nothing), so without this they would still
         -- score, and still be named, in people's stacks.
         and not private.is_hidden_from_me(af.artist_id)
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
             -- 0030: never name a suspended artist.
             and not private.is_hidden_from_me(a.id)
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
  'The caller''s ranked stack, built on demand and cached for 24 hours. Returns offer ids, never candidate ids. Requires the caller to have a photo set to everyone (P0046). Excludes anybody in a blocked pair, and any pair that has ever had a block, at build time and again on every read, so a block applies to offers that were already cached and an unblocked pair never comes back (0029). 0030: a suspended artist is neither scored as a shared interest nor named in a reason.';

revoke all on function public.my_matches() from public;
revoke all on function public.my_matches() from anon;
grant execute on function public.my_matches() to authenticated;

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
               -- 0030: a suspended artist is not a shared interest.
               and not private.is_hidden_from_me(a.id)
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
  'The photos (Everyone only, slot order) and the shared artists, songs and genres behind one of the caller''s match offers. Never returns the candidate''s id; the photo paths carry it inside the path (accepted, docs/SECURITY.md). Not the caller''s offer, no such offer, or a blocked pair: P0047. Already decided: P0048. 0030: never lists a suspended artist among the artists you both follow.';

revoke all on function public.match_detail(uuid) from public;
revoke all on function public.match_detail(uuid) from anon;
grant execute on function public.match_detail(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- set_photo_slot(), replaced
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

  -- 0030: a slot that holds a taken-down photo is frozen. Its owner can neither
  -- replace it, clear it nor change who sees it: a manager's decision is
  -- undone by an admin and by nobody else. Checked before anything is read from
  -- storage, so an upload the app already made is the app's to clean up.
  if exists (
    select 1
      from public.profile_photos pp
     where pp.user_id = v_uid
       and pp.position = p_position
       and pp.visibility = 'taken_down'
  ) then
    raise exception 'photo_taken_down'
      using errcode = 'P0065',
            hint = 'This photo was removed after a report and cannot be changed.';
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
  'Records an uploaded object into a slot and returns the displaced path, or null. The path is built from the caller''s own id; no client supplies one. New rows take the default visibility rather than inheriting the replaced photo''s. 0030: refuses a slot that holds a taken-down photo (P0065).';

revoke all on function public.set_photo_slot(integer, uuid) from public;
revoke all on function public.set_photo_slot(integer, uuid) from anon;
grant execute on function public.set_photo_slot(integer, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- clear_photo_slot(), replaced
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

  -- 0030: a slot that holds a taken-down photo is frozen. Its owner can neither
  -- replace it, clear it nor change who sees it: a manager's decision is
  -- undone by an admin and by nobody else. Checked before anything is read from
  -- storage, so an upload the app already made is the app's to clean up.
  if exists (
    select 1
      from public.profile_photos pp
     where pp.user_id = v_uid
       and pp.position = p_position
       and pp.visibility = 'taken_down'
  ) then
    raise exception 'photo_taken_down'
      using errcode = 'P0065',
            hint = 'This photo was removed after a report and cannot be changed.';
  end if;

  delete from public.profile_photos pp
   where pp.user_id = v_uid
     and pp.position = p_position
  returning pp.path into v_old;

  return v_old;
end;
$$;

comment on function public.clear_photo_slot(integer) is
  'Empties one slot and returns the path of the object to delete, or null if it was already empty. Leaves a hole; nothing shifts up. 0030: refuses a slot that holds a taken-down photo (P0065).';

revoke all on function public.clear_photo_slot(integer) from public;
revoke all on function public.clear_photo_slot(integer) from anon;
grant execute on function public.clear_photo_slot(integer) to authenticated;

-- ---------------------------------------------------------------------------
-- set_photo_visibility(), replaced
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

  -- 0030: a slot that holds a taken-down photo is frozen. Its owner can neither
  -- replace it, clear it nor change who sees it: a manager's decision is
  -- undone by an admin and by nobody else. Checked before anything is read from
  -- storage, so an upload the app already made is the app's to clean up.
  if exists (
    select 1
      from public.profile_photos pp
     where pp.user_id = v_uid
       and pp.position = p_position
       and pp.visibility = 'taken_down'
  ) then
    raise exception 'photo_taken_down'
      using errcode = 'P0065',
            hint = 'This photo was removed after a report and cannot be changed.';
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
  'Sets one slot''s visibility to everyone, matches or hidden. Refuses an unknown value (P0036) and an empty slot (P0038); no owner is special-cased. 0030: refuses a slot that holds a taken-down photo (P0065); taken_down is not a value a caller can set.';

revoke all on function public.set_photo_visibility(integer, text) from public;
revoke all on function public.set_photo_visibility(integer, text) from anon;
grant execute on function public.set_photo_visibility(integer, text) to authenticated;

-- ---------------------------------------------------------------------------
-- referral_link_status(), replaced
-- ---------------------------------------------------------------------------
create or replace function public.referral_link_status(p_slug text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_link public.referral_links%rowtype;
  v_settings public.app_settings%rowtype;
  v_day_start timestamptz;
  v_joins integer;
  v_members integer;
  v_today integer;
  v_status text;
  v_label text;
begin
  select * into v_settings from public.app_settings s where s.id;

  select * into v_link
    from public.referral_links l
   where l.slug = lower(btrim(coalesce(p_slug, '')));

  if not found then
    return jsonb_build_object(
      'status', 'invalid',
      'label', null,
      'kind', null,
      'terms_version', v_settings.terms_version
    );
  end if;

  -- 0030: a link whose OWNER is suspended reads as closed, exactly like a
  -- switched-off one, and the link's own `active` flag is left alone: lifting
  -- the suspension is all it takes to open it again. A campaign link has no
  -- owner and is never affected.
  if not v_link.active
     or not coalesce(v_settings.signups_open, true)
     or exists (
           select 1
             from public.profiles op
            where op.id = v_link.owner_id
              and op.suspended_at is not null
         ) then
    v_status := 'closed';
  else
    select count(*)::integer into v_joins
      from public.profiles p
     where p.referred_by_link = v_link.id;

    select count(*)::integer into v_members from public.profiles;

    v_day_start := public.lagos_day_start();

    select count(*)::integer into v_today
      from public.profiles p
     where p.created_at >= v_day_start
       and p.created_at < v_day_start + interval '1 day';

    if v_joins >= v_link.max_joins
       or v_members >= v_settings.max_members
       or v_today >= v_settings.max_joins_per_day then
      v_status := 'full';
    else
      v_status := 'open';
    end if;
  end if;

  -- A closed or full link shows no name at all: there is nothing to do on the
  -- page except sign in, and the label would be the only thing leaked.
  if v_status = 'open' then
    v_label := case
                 when v_link.kind = 'member' then 'a member'
                 else v_link.label
               end;
  end if;

  return jsonb_build_object(
    'status', v_status,
    'label', v_label,
    'kind', v_link.kind,
    'terms_version', v_settings.terms_version
  );
end;
$$;

comment on function public.referral_link_status(text) is
  'Open/full/closed/invalid for a slug, plus a label that is never a member''s name and the terms version to record consent against. Anon may call it: the join page runs before sign-in. 0030: closed while the link''s owner is suspended.';

revoke all on function public.referral_link_status(text) from public;
grant execute on function public.referral_link_status(text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- redeem_referral(), replaced
-- ---------------------------------------------------------------------------
create or replace function public.redeem_referral(
  p_slug text,
  p_age_confirmed boolean,
  p_terms_accepted boolean,
  p_terms_version text
)
-- It returns the acceptance timestamp, not the profile row. An earlier draft
-- returned `public.profiles`, which at the moment of a join is harmless —
-- photo_path, is_admin and is_manager are all still null or false — but which
-- would start leaking the day somebody adds a column. The app ignores the
-- value either way: success is the absence of an exception.
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_link public.referral_links%rowtype;
  v_settings public.app_settings%rowtype;
  v_accepted timestamptz;
  v_display_name text;
  v_day_start timestamptz;
  v_joins integer;
  v_members integer;
  v_today integer;
  v_referred_by uuid;
  v_terms text := left(btrim(coalesce(p_terms_version, '')), 40);
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  -- Both boxes are required, and `is not true` also rejects null.
  if p_age_confirmed is not true or p_terms_accepted is not true then
    raise exception 'consent_required' using errcode = 'P0023';
  end if;

  select * into v_settings from public.app_settings s where s.id;

  -- A blank version fails this too: app_settings.terms_version is constrained
  -- non-blank, so '' can never match it.
  if v_terms <> v_settings.terms_version then
    raise exception 'terms_version_mismatch' using errcode = 'P0030';
  end if;

  -- Already a member: refuse before touching anything else. Mirrors
  -- redeem_invite()'s already_member, with a new code because P0004 is
  -- ASSERT_FAILURE.
  if exists (select 1 from public.profiles p where p.id = v_uid) then
    raise exception 'already_member' using errcode = 'P0024';
  end if;

  select * into v_link
    from public.referral_links l
   where l.slug = lower(btrim(coalesce(p_slug, '')));

  if not found then
    raise exception 'referral_invalid' using errcode = 'P0017';
  end if;

  -- 0030: the same refusal, and the same words, as a switched-off link. Nothing
  -- is deactivated.
  if not v_link.active
     or exists (
           select 1
             from public.profiles op
            where op.id = v_link.owner_id
              and op.suspended_at is not null
         ) then
    raise exception 'referral_inactive' using errcode = 'P0018';
  end if;

  if not coalesce(v_settings.signups_open, true) then
    raise exception 'signups_closed' using errcode = 'P0020';
  end if;

  -- ---- the caps, under one lock -------------------------------------------
  perform pg_advisory_xact_lock(hashtext('ohun:referral:join')::bigint);

  select count(*)::integer into v_joins
    from public.profiles p
   where p.referred_by_link = v_link.id;
  if v_joins >= v_link.max_joins then
    raise exception 'referral_full' using errcode = 'P0019';
  end if;

  select count(*)::integer into v_members from public.profiles;
  if v_members >= v_settings.max_members then
    raise exception 'campus_full' using errcode = 'P0021';
  end if;

  v_day_start := public.lagos_day_start();

  select count(*)::integer into v_today
    from public.profiles p
   where p.created_at >= v_day_start
     and p.created_at < v_day_start + interval '1 day';
  if v_today >= v_settings.max_joins_per_day then
    raise exception 'daily_join_limit' using errcode = 'P0022';
  end if;

  -- ---- the profile --------------------------------------------------------
  -- Same derivation as redeem_invite(): "kemi.o2" -> "Kemi O". The address is
  -- read here and nowhere else, and is neither stored nor returned.
  select coalesce(
           nullif(
             initcap(
               btrim(
                 regexp_replace(
                   regexp_replace(split_part(u.email, '@', 1), '[0-9]+', '', 'g'),
                   '[._-]+', ' ', 'g'
                 )
               )
             ),
             ''
           ),
           'New listener'
         )
  into v_display_name
  from auth.users u
  where u.id = v_uid;

  -- A self-referral is stored as null rather than as the link. The owner cannot
  -- normally be the joiner — owning a link needs a profile, and a profile is
  -- what this function creates — but a row that says "I referred myself" would
  -- inflate the owner's count, so it is dropped rather than trusted.
  v_referred_by := case when v_link.owner_id = v_uid then null else v_link.id end;

  insert into public.profiles (
    id, display_name, referred_by_link,
    age_confirmed_at, terms_accepted_at, terms_version
  )
  values (
    v_uid,
    left(coalesce(v_display_name, 'New listener'), 40),
    v_referred_by,
    now(), now(), v_terms
  )
  on conflict (id) do nothing
  returning terms_accepted_at into v_accepted;

  if v_accepted is null then
    -- Another call for this same user won the race. Raise rather than fall
    -- through: the caller is a member already, and the transaction rolls back.
    raise exception 'already_member' using errcode = 'P0024';
  end if;

  return v_accepted;
end;
$$;

comment on function public.redeem_referral(text, boolean, boolean, text) is
  'Creates the caller''s profile through a referral link and returns the acceptance time, never the profile row. Records consent against the version in force and refuses any other; issues no invite codes. Caps are checked under one advisory lock. 0030: refused as inactive (P0018) while the link''s owner is suspended; suspended members still count toward the member cap.';

revoke all on function public.redeem_referral(text, boolean, boolean, text) from public;
revoke all on function public.redeem_referral(text, boolean, boolean, text) from anon;
grant execute on function public.redeem_referral(text, boolean, boolean, text) to authenticated;


-- ---------------------------------------------------------------------------
-- Policies
-- ---------------------------------------------------------------------------

-- The tracks read policy, as 0029 left it plus ONE branch: a manager reads a
-- PUBLISHED track that has an OPEN report on it, and only that. It sits outside
-- the blocked-pair test, so a manager who once blocked the artist, or an artist
-- who is suspended, can still be reviewed. Everything that gates on this policy
-- follows without being touched: /api/play/[id] and the audio storage read
-- policy (its subquery runs as the caller and sees through THIS policy), so a
-- manager can hear what was reported and nothing they were not sent.
--
-- `(select public.is_manager())` is an initplan, evaluated once per statement
-- and not once per row, so the feed does not pay for it.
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
      or (
        status = 'published'
        and (select public.is_manager())
        and private.has_open_report_on_track(id)
      )
    )
  );

-- A taken-down track cannot be edited by its artist either: its title and cover
-- are what the report was about, and an edit would be a way to tidy the
-- evidence. Everything else about the policy is 0009's.
drop policy if exists tracks_update_own on public.tracks;
create policy tracks_update_own
  on public.tracks
  for update
  to authenticated
  using (
    public.is_member()
    and artist_id = (select auth.uid())
    and status <> 'taken_down'
  )
  with check (public.is_member() and artist_id = (select auth.uid()));

-- A suspended member cannot edit their own profile. This policy never asked
-- is_member() before, so the column grants were the only thing standing between
-- a suspended member and their own name and handles. suspended_at itself is in
-- no grant, so no member of any kind can write it from a client.
drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own
  on public.profiles
  for update
  to authenticated
  using (id = (select auth.uid()) and public.is_member())
  with check (id = (select auth.uid()) and public.is_member());

-- The owner can delete their own photo files, as 0013 intended, but not the
-- file behind a taken-down photo: an admin's reversal has to find it, and so
-- does anybody who needs to see what was reported. The row cannot be deleted
-- either (clear_photo_slot refuses), so this closes the one remaining door.
-- The two flows 0013 built this policy for, cleaning up after a failed record
-- and removing the old file after a replace, both delete a file whose row is
-- already gone, so neither is affected.
drop policy if exists avatars_delete_own on storage.objects;
create policy avatars_delete_own
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'avatars'
    and public.is_member()
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and not private.photo_taken_down(name)
  );

commit;
