-- Referral links, step 2: artist applications and the team roster.
--
-- Two things that were SQL-editor chores become app surfaces.
--
--   Becoming an artist. A member applies, a manager approves, and the row in
--   public.artists is written by decide_application() instead of by hand.
--   0016's artists_create_artist_link trigger then produces that artist's
--   referral link in the same transaction, exactly as it does for a
--   hand-written insert — this migration adds no link logic of its own.
--
--   The team. set_manager() and set_admin() move the two role columns, which
--   until now could only be changed with an UPDATE in the SQL editor.
--
-- ---------------------------------------------------------------------------
-- Error codes: P0039 to P0045, continuing from P0038 (0022). P0010 and P0037
-- stay free. NEVER P0004 — ASSERT_FAILURE is not caught by `when others`.
--
-- Reused rather than reinvented, because the meaning is identical:
--   28000 not_authenticated     P0023 consent_required   (0017)
--   P0026 manager_only          P0027 admin_only         (0018)
--   P0029 invalid input         P0031 not_a_member       (0017, 0018)
--
-- New here:
--   P0039 already_artist        P0040 application_pending
--   P0041 application_not_open  P0042 artist_name_taken
--   P0043 own_application       P0044 last_admin
--   P0045 no_such_member
-- ---------------------------------------------------------------------------
--
-- Re-runnable, and not wrapped in begin/commit. Every statement is `create
-- table if not exists`, `create index if not exists` or `create or replace
-- function`, and none of these eight functions has existed before, so there is
-- no 42P13 return-type risk of the kind docs/STATUS.md describes for 0017 and
-- 0018. If a later revision of this file changes one of their return types,
-- that risk appears and the drop-first rule in STATUS applies.

-- ---------------------------------------------------------------------------
-- artist_applications
--
-- One row per application, kept after it is decided. A declined applicant may
-- apply again and gets a NEW row; the old one stays as the record of what was
-- asked and answered. That is why the "one at a time" rule is a partial unique
-- index on the pending rows rather than a unique constraint on user_id.
--
-- The three artist_name checks MIRROR 0009's checks on public.artists exactly.
-- An application carrying a name that table would refuse is an application
-- that can never be approved, and refusing it while the applicant is still
-- typing is the difference between them fixing it and a manager meeting an
-- error they cannot explain.
--
-- artist_applications_decision_complete requires decided_at, not decided_by.
-- decided_by is `on delete set null`, so a decided row whose manager later
-- leaves would violate a stricter check and block that profile's deletion.
-- ---------------------------------------------------------------------------
create table if not exists public.artist_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  artist_name text not null,
  rights_confirmed_at timestamptz not null default now(),
  status text not null default 'pending',
  decided_by uuid references public.profiles (id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default now(),

  constraint artist_applications_status_known
    check (status in ('pending', 'approved', 'declined')),

  constraint artist_applications_name_length
    check (char_length(artist_name) between 1 and 40),
  constraint artist_applications_name_not_blank
    check (btrim(artist_name) <> ''),
  constraint artist_applications_name_no_control
    check (artist_name !~ '[[:cntrl:]]'),

  constraint artist_applications_decision_complete
    check (
      (status = 'pending' and decided_at is null and decided_by is null)
      or
      (status <> 'pending' and decided_at is not null)
    )
);

comment on table public.artist_applications is
  'One row per request to become an artist, kept after the decision. No client grants; apply_to_be_artist(), my_artist_application(), list_pending_applications() and decide_application() are the only ways in and out.';
comment on column public.artist_applications.rights_confirmed_at is
  'When the applicant confirmed they own what they will upload. Stamped by the database, but only after apply_to_be_artist() has been passed p_rights_confirmed = true, the same shape accept_terms() uses for age.';
comment on column public.artist_applications.decided_by is
  'The manager who decided. Null for a pending row, and null again if that manager''s profile is later deleted. Never returned to a client.';

-- One open application per person. Decided rows are exempt, which is what
-- makes re-applying after a decline possible.
create unique index if not exists artist_applications_one_pending
  on public.artist_applications (user_id)
  where status = 'pending';

-- The manager queue reads pending rows oldest first.
create index if not exists artist_applications_pending_idx
  on public.artist_applications (created_at)
  where status = 'pending';

-- ---------------------------------------------------------------------------
-- No client access at all, same as profile_photos (0022).
--
-- RLS is on because every table in this schema has it, and there are
-- deliberately NO policies: a policy without a grant is inert, and the grants
-- are revoked. A SELECT policy would be the wrong shape in any case — it would
-- have to expose user_id, which is a person's id, to return anything.
-- ---------------------------------------------------------------------------
alter table public.artist_applications enable row level security;

revoke all on table public.artist_applications from anon;
revoke all on table public.artist_applications from authenticated;
revoke all on table public.artist_applications from public;

-- ---------------------------------------------------------------------------
-- Two comments that stopped being true the moment this file landed.
--
-- Rewritten rather than deleted: a comment that no longer describes the
-- database is worse than no comment, and the honest version of each one is
-- the thing somebody reading the table actually needs.
-- ---------------------------------------------------------------------------
comment on column public.profiles.is_admin is
  'The FIRST admin is still a manual promotion — update this column in the SQL editor, because no admin exists yet to grant it. Every admin after that is made and unmade by an existing admin through set_admin(email, enabled) in 0024, which is SECURITY DEFINER and so needs no column privilege: authenticated still has none on this column and must never be given one. set_admin() refuses to demote the last remaining admin.';

comment on table public.artists is
  'One row per person who may publish tracks. Written by decide_application() (0024) when a manager approves an application — that is the client insert path, and there is no other. A direct insert in the SQL editor remains the emergency fallback and still fires artists_create_artist_link, so a hand-made artist is indistinguishable from an approved one.';

-- ---------------------------------------------------------------------------
-- apply_to_be_artist()
--
-- Takes the rights confirmation as an argument and refuses without it, which
-- is accept_terms()'s shape (0017) and for the same reason: the stamp then
-- records something the database was told, not something it assumed.
--
-- The artists name check runs here as well as in decide_application(). It is
-- not a guarantee — the name can be taken in the window between applying and
-- being decided, which is why the other end checks again — but it means the
-- applicant hears "that name is taken" while they can still pick another,
-- instead of a manager hearing it days later on their behalf.
--
-- Returns the confirmation time rather than the row, like redeem_referral()
-- and accept_terms(), so no column this table may gain can leak by accident.
-- ---------------------------------------------------------------------------
create or replace function public.apply_to_be_artist(
  p_artist_name text,
  p_rights_confirmed boolean
)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_name text := btrim(coalesce(p_artist_name, ''));
  v_confirmed timestamptz := now();
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  if not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  if p_rights_confirmed is not true then
    raise exception 'consent_required' using errcode = 'P0023';
  end if;

  -- Checked here as well as by the table constraints so the refusal is a code
  -- the app can turn into a sentence, rather than a bare 23514.
  if char_length(v_name) < 1
     or char_length(v_name) > 40
     or v_name ~ '[[:cntrl:]]' then
    raise exception 'invalid_name' using errcode = 'P0029';
  end if;

  if public.is_artist() then
    raise exception 'already_artist' using errcode = 'P0039';
  end if;

  if exists (
    select 1
      from public.artist_applications a
     where a.user_id = v_uid
       and a.status = 'pending'
  ) then
    raise exception 'application_pending' using errcode = 'P0040';
  end if;

  -- Matches the expression artists_name_unique is built on, so the index is
  -- usable and the answer is the same one the insert would give.
  if exists (
    select 1
      from public.artists ar
     where lower(btrim(ar.artist_name)) = lower(v_name)
  ) then
    raise exception 'artist_name_taken' using errcode = 'P0042';
  end if;

  -- The exists() above is a read followed by a write, so two taps arriving
  -- together can both pass it. The partial index is the real rule and this
  -- turns its 23505 into the same answer the slower caller would have got.
  begin
    insert into public.artist_applications (
      user_id, artist_name, rights_confirmed_at
    )
    values (v_uid, v_name, v_confirmed);
  exception
    when unique_violation then
      raise exception 'application_pending' using errcode = 'P0040';
  end;

  return v_confirmed;
end;
$$;

comment on function public.apply_to_be_artist(text, boolean) is
  'Any member, once at a time. Records a pending application and returns the rights-confirmation time. Refuses without the confirmation, from an existing artist, while one is open, or for a name public.artists already holds.';

revoke all on function public.apply_to_be_artist(text, boolean) from public;
revoke all on function public.apply_to_be_artist(text, boolean) from anon;
grant execute on function public.apply_to_be_artist(text, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- my_artist_application()
--
-- The caller's own latest application, which is the pending one when there is
-- one: a new row cannot be created while another is open, so "newest" and
-- "open" can never disagree.
--
-- decided_by is deliberately absent. It is a person's id, and docs/SECURITY.md
-- says no function returns one — the applicant has no business knowing which
-- manager decided, and the screen has nothing to do with the answer.
-- ---------------------------------------------------------------------------
create or replace function public.my_artist_application()
returns table (
  id uuid,
  artist_name text,
  status text,
  created_at timestamptz,
  decided_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  return query
    select a.id, a.artist_name, a.status, a.created_at, a.decided_at
      from public.artist_applications a
     where a.user_id = v_uid
     order by a.created_at desc
     limit 1;
end;
$$;

comment on function public.my_artist_application() is
  'The caller''s latest application, or no rows. Never returns who decided it.';

revoke all on function public.my_artist_application() from public;
revoke all on function public.my_artist_application() from anon;
grant execute on function public.my_artist_application() to authenticated;

-- ---------------------------------------------------------------------------
-- my_roles()
--
-- One round trip for a screen whose rows depend on four answers. /settings
-- would otherwise ask is_artist(), is_manager(), is_admin() and
-- my_artist_application() separately, which is four trips to Postgres to draw
-- four list items.
--
-- is_manager is TRUE FOR AN ADMIN, because public.is_manager() is (0018). A
-- caller deciding which rows to draw wants exactly that: an admin sees the
-- manager screens as well as their own.
-- ---------------------------------------------------------------------------
create or replace function public.my_roles()
returns table (
  is_artist boolean,
  is_manager boolean,
  is_admin boolean,
  application_status text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  -- Schema-qualified calls, which the search_path rule requires anyway and
  -- which also keeps them unambiguous against the output names above.
  return query
    select public.is_artist(),
           public.is_manager(),
           public.is_admin(),
           (select a.status
              from public.artist_applications a
             where a.user_id = v_uid
             order by a.created_at desc
             limit 1);
end;
$$;

comment on function public.my_roles() is
  'The caller''s four role answers in one row, for drawing role-dependent navigation. is_manager is true for an admin. application_status is null when they have never applied.';

revoke all on function public.my_roles() from public;
revoke all on function public.my_roles() from anon;
grant execute on function public.my_roles() to authenticated;

-- ---------------------------------------------------------------------------
-- list_pending_applications()
--
-- The manager queue, oldest first. Returns the application id because
-- decide_application() needs one, and the applicant's display_name because a
-- queue of anonymous rows cannot be judged — but NOT their user id and NOT
-- their email. A manager decides whether a name may publish, which needs
-- neither.
-- ---------------------------------------------------------------------------
create or replace function public.list_pending_applications()
returns table (
  id uuid,
  display_name text,
  artist_name text,
  created_at timestamptz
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
    select a.id, p.display_name, a.artist_name, a.created_at
      from public.artist_applications a
      join public.profiles p on p.id = a.user_id
     where a.status = 'pending'
     order by a.created_at asc
     limit 200;
end;
$$;

comment on function public.list_pending_applications() is
  'Managers only. Up to 200 open applications, oldest first. Never returns the applicant''s id or email.';

revoke all on function public.list_pending_applications() from public;
revoke all on function public.list_pending_applications() from anon;
grant execute on function public.list_pending_applications() to authenticated;

-- ---------------------------------------------------------------------------
-- decide_application()
--
-- Approving writes public.artists, and 0016's after-insert trigger writes the
-- artist's referral link in the same transaction. Nothing here knows about
-- links, which is the point: an approved artist and a hand-made one reach the
-- same state by the same path.
--
-- The row is taken FOR UPDATE. Two managers working the queue cannot both
-- decide one application: the second waits, then finds it is no longer
-- pending and gets P0041.
--
-- P0041 covers three cases on purpose — no such id, already decided, someone
-- else's stale screen. The copy is the same for all three ("reload"), and it
-- declines to confirm whether an id exists.
--
-- The two unique violations an approval can raise are told apart by CONSTRAINT
-- NAME, not by guessing. artists_name_unique means the name went to somebody
-- else since the application was made; artists_pkey means this person was made
-- an artist by hand while the application sat in the queue. Anything else is
-- re-raised untouched rather than described wrongly.
-- ---------------------------------------------------------------------------
create or replace function public.decide_application(
  p_application_id uuid,
  p_approved boolean
)
returns table (
  status text,
  artist_name text,
  decided_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_app public.artist_applications%rowtype;
  v_status text;
  v_decided timestamptz := now();
  v_constraint text;
begin
  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  select a.* into v_app
    from public.artist_applications a
   where a.id = p_application_id
     and a.status = 'pending'
     for update;

  if not found then
    raise exception 'application_not_open' using errcode = 'P0041';
  end if;

  -- A manager may not decide their own. An admin may: somebody has to be able
  -- to, and the roster is small enough that the alternative is a queue nobody
  -- can clear.
  if v_app.user_id = v_uid and not public.is_admin() then
    raise exception 'own_application' using errcode = 'P0043';
  end if;

  v_status := case when p_approved then 'approved' else 'declined' end;

  if p_approved then
    begin
      insert into public.artists (id, artist_name)
      values (v_app.user_id, v_app.artist_name);
    exception
      when unique_violation then
        get stacked diagnostics v_constraint = constraint_name;

        if v_constraint = 'artists_name_unique' then
          raise exception 'artist_name_taken' using errcode = 'P0042';
        elsif v_constraint = 'artists_pkey' then
          raise exception 'already_artist' using errcode = 'P0039';
        else
          raise;
        end if;
    end;
  end if;

  update public.artist_applications as a
     set status = v_status,
         decided_by = v_uid,
         decided_at = v_decided
   where a.id = v_app.id;

  return query select v_status, v_app.artist_name, v_decided;
end;
$$;

comment on function public.decide_application(uuid, boolean) is
  'Managers only, on an open application only. Approving inserts public.artists, which fires the 0016 trigger that creates the artist''s referral link. A manager cannot decide their own unless they are an admin.';

revoke all on function public.decide_application(uuid, boolean) from public;
revoke all on function public.decide_application(uuid, boolean) from anon;
grant execute on function public.decide_application(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- set_manager() / set_admin()
--
-- Both take an EMAIL, because neither returns a person's id and so there is
-- no id for a screen to hand back. The roster from list_managers() is keyed
-- the same way, which keeps the pair consistent.
--
-- The email-to-profile lookup is written out in both rather than factored into
-- a helper. A helper would be a function whose entire job is to return a
-- person's id, which is the shape docs/SECURITY.md warns about; four lines
-- twice is the cheaper half of that trade.
--
-- SELECT INTO STRICT on purpose. Plain SELECT INTO takes the first row and
-- says nothing about a second, which would quietly promote the wrong person if
-- two rows ever matched. STRICT raises instead, and both outcomes answer the
-- caller the same way: this email is not one I can act on.
--
-- Note for whoever reads the logs: the address is a function ARGUMENT, so a
-- failing call can put it in the Postgres statement log. docs/SECURITY.md's
-- rule about never logging emails is about our own logging; this is the
-- database's, it is admin-only, and it is written down rather than hidden.
-- ---------------------------------------------------------------------------
create or replace function public.set_manager(
  p_email text,
  p_enabled boolean
)
returns table (
  display_name text,
  is_manager boolean,
  is_admin boolean
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_target uuid;
begin
  if not public.is_admin() then
    raise exception 'admin_only' using errcode = 'P0027';
  end if;

  if char_length(v_email) < 3
     or char_length(v_email) > 254
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+$' then
    raise exception 'invalid_email' using errcode = 'P0029';
  end if;

  begin
    select p.id into strict v_target
      from auth.users u
      join public.profiles p on p.id = u.id
     where lower(u.email) = v_email;
  exception
    when no_data_found then
      raise exception 'no_such_member' using errcode = 'P0045';
    when too_many_rows then
      raise exception 'no_such_member' using errcode = 'P0045';
  end;

  update public.profiles as p
     set is_manager = coalesce(p_enabled, false)
   where p.id = v_target;

  return query
    select p.display_name, p.is_manager, p.is_admin
      from public.profiles p
     where p.id = v_target;
end;
$$;

comment on function public.set_manager(text, boolean) is
  'Admins only. Turns the manager role on or off for the member with this email and returns their name and both flags. Never returns an id.';

revoke all on function public.set_manager(text, boolean) from public;
revoke all on function public.set_manager(text, boolean) from anon;
grant execute on function public.set_manager(text, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- set_admin()
--
-- The last-admin guard is written as "would this leave zero admins", not as
-- "are you demoting yourself". Only an admin can reach this function, so the
-- two are the same thing today; the broader form stays correct if that ever
-- changes, and it is the condition anybody reading it expects.
--
-- The `and is_admin` half of the test matters: demoting somebody who is not an
-- admin while one admin remains must be a quiet no-op, not a refusal.
-- ---------------------------------------------------------------------------
create or replace function public.set_admin(
  p_email text,
  p_enabled boolean
)
returns table (
  display_name text,
  is_manager boolean,
  is_admin boolean
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_target uuid;
begin
  if not public.is_admin() then
    raise exception 'admin_only' using errcode = 'P0027';
  end if;

  if char_length(v_email) < 3
     or char_length(v_email) > 254
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+$' then
    raise exception 'invalid_email' using errcode = 'P0029';
  end if;

  begin
    select p.id into strict v_target
      from auth.users u
      join public.profiles p on p.id = u.id
     where lower(u.email) = v_email;
  exception
    when no_data_found then
      raise exception 'no_such_member' using errcode = 'P0045';
    when too_many_rows then
      raise exception 'no_such_member' using errcode = 'P0045';
  end;

  if coalesce(p_enabled, false) is false
     and exists (
       select 1
         from public.profiles p
        where p.id = v_target
          and p.is_admin
     )
     and (select count(*) from public.profiles p where p.is_admin) <= 1
  then
    raise exception 'last_admin' using errcode = 'P0044';
  end if;

  update public.profiles as p
     set is_admin = coalesce(p_enabled, false)
   where p.id = v_target;

  return query
    select p.display_name, p.is_manager, p.is_admin
      from public.profiles p
     where p.id = v_target;
end;
$$;

comment on function public.set_admin(text, boolean) is
  'Admins only. Turns the admin role on or off for the member with this email. Refuses any change that would leave the campus with no admin at all.';

revoke all on function public.set_admin(text, boolean) from public;
revoke all on function public.set_admin(text, boolean) from anon;
grant execute on function public.set_admin(text, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- list_managers()
--
-- The roster, and the one function in this app that returns anybody's email.
-- It is admin-only, it is limited to people who already hold a role, and the
-- address is what set_manager() and set_admin() take — two members can share a
-- display name, so a roster of names alone could not be acted on safely.
--
-- u.email is varchar in auth.users and the cast is load-bearing: without it
-- the row shape does not match this function's result type and every call
-- raises 42804.
-- ---------------------------------------------------------------------------
create or replace function public.list_managers()
returns table (
  display_name text,
  email text,
  is_manager boolean,
  is_admin boolean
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
    select p.display_name, u.email::text, p.is_manager, p.is_admin
      from public.profiles p
      join auth.users u on u.id = p.id
     where p.is_manager or p.is_admin
     order by p.is_admin desc, p.display_name asc
     limit 200;
end;
$$;

comment on function public.list_managers() is
  'Admins only. Everybody holding a manager or admin role, admins first. Returns the email because set_manager() and set_admin() are keyed by it; returns no ids.';

revoke all on function public.list_managers() from public;
revoke all on function public.list_managers() from anon;
grant execute on function public.list_managers() to authenticated;
