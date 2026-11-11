-- Referral links, step 3: counts, and the manager surface.
--
-- Every function that reports on links returns numbers. None returns a person.
-- That is the product promise the link copy makes — "will see how many people
-- joined through their link, never who" — and it is enforced by the return
-- types, not by a policy that could be forgotten.
--
-- "active" has one definition, used by every function below: a member who
-- joined through the link and has at least one track_plays row inside the
-- first seven days after their profile was created. It measures whether the
-- invite produced a listener, not whether the account still exists.
--
-- Error codes continue from 0017 and never use P0004.

-- ---------------------------------------------------------------------------
-- is_manager()
--
-- The gate for the whole manager surface. SECURITY DEFINER because it reads a
-- row of public.profiles that the caller does not own — profiles_select_own
-- would hide it, and every manager check would silently read false.
--
-- Managers are not admins: a manager may create campaign links, switch links
-- off and adjust a single link's cap. Changing the campus ceilings or the terms
-- version is admin-only, in update_limits() and set_terms_version() below.
-- ---------------------------------------------------------------------------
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
       and (p.is_manager or p.is_admin)
  );
$$;

comment on function public.is_manager() is
  'True for a manager or an admin. SECURITY DEFINER because profiles RLS would hide the row from the caller.';

revoke all on function public.is_manager() from public;
revoke all on function public.is_manager() from anon;
grant execute on function public.is_manager() to authenticated;

-- ---------------------------------------------------------------------------
-- is_admin()
--
-- Same reasoning as is_manager(), and the one place the admin check lives.
-- update_limits() and set_terms_version() both call it rather than repeating
-- the subquery, which is how the two would otherwise drift.
-- ---------------------------------------------------------------------------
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
       and p.is_admin
  );
$$;

comment on function public.is_admin() is
  'True for an admin. SECURITY DEFINER because profiles RLS would hide the row from the caller.';

revoke all on function public.is_admin() from public;
revoke all on function public.is_admin() from anon;
grant execute on function public.is_admin() to authenticated;

-- ---------------------------------------------------------------------------
-- get_limits()
--
-- The admin screen has to show the numbers before it can offer to change them,
-- and the "New link" sheet has to prefill the campaign default. app_settings
-- has no client grants at all, so without this there is no way to read it:
-- update_limits() returns the row, but only after writing it, which is no use
-- to a screen that is only displaying.
--
-- Manager-readable rather than admin-only. A manager who can create a campaign
-- link can already discover campaign_default_max_joins by creating one and
-- reading its cap back, so withholding the row would protect nothing while
-- making their own screen lie to them. Changing any of it stays admin-only.
-- ---------------------------------------------------------------------------
create or replace function public.get_limits()
returns public.app_settings
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_row public.app_settings%rowtype;
begin
  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  select * into v_row from public.app_settings s where s.id;

  return v_row;
end;
$$;

comment on function public.get_limits() is
  'Managers and admins. The current ceilings and terms version, for display and for prefilling the new-link form.';

revoke all on function public.get_limits() from public;
revoke all on function public.get_limits() from anon;
grant execute on function public.get_limits() to authenticated;

-- ---------------------------------------------------------------------------
-- my_member_link() / my_artist_link()
--
-- The caller's own link, with its counts. Same shape for both, because the
-- invite screen and the studio card show the same numbers.
--
-- A member who has no link yet — impossible after the 0016 trigger, but
-- possible for a row created before it and not backfilled — simply returns no
-- rows. The app treats that as "no link to show" rather than as an error.
-- ---------------------------------------------------------------------------
create or replace function public.my_member_link()
returns table (
  slug text,
  joins integer,
  active_7d integer,
  max_joins integer,
  active boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.slug,
         (select count(*)::integer
            from public.profiles p
           where p.referred_by_link = l.id),
         (select count(*)::integer
            from public.profiles p
           where p.referred_by_link = l.id
             and exists (
               select 1
                 from public.track_plays tp
                where tp.user_id = p.id
                  and tp.played_at >= p.created_at
                  and tp.played_at <= p.created_at + interval '7 days'
             )),
         l.max_joins,
         l.active
    from public.referral_links l
   where l.owner_id = (select auth.uid())
     and l.kind = 'member'
   limit 1;
$$;

comment on function public.my_member_link() is
  'The caller''s member link and its counts. Never returns who joined.';

revoke all on function public.my_member_link() from public;
revoke all on function public.my_member_link() from anon;
grant execute on function public.my_member_link() to authenticated;

create or replace function public.my_artist_link()
returns table (
  slug text,
  joins integer,
  active_7d integer,
  max_joins integer,
  active boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.slug,
         (select count(*)::integer
            from public.profiles p
           where p.referred_by_link = l.id),
         (select count(*)::integer
            from public.profiles p
           where p.referred_by_link = l.id
             and exists (
               select 1
                 from public.track_plays tp
                where tp.user_id = p.id
                  and tp.played_at >= p.created_at
                  and tp.played_at <= p.created_at + interval '7 days'
             )),
         l.max_joins,
         l.active
    from public.referral_links l
   where l.owner_id = (select auth.uid())
     and l.kind = 'artist'
   limit 1;
$$;

comment on function public.my_artist_link() is
  'The caller''s artist link and its counts, for the studio card.';

revoke all on function public.my_artist_link() from public;
revoke all on function public.my_artist_link() from anon;
grant execute on function public.my_artist_link() to authenticated;

-- ---------------------------------------------------------------------------
-- artist_share_slug()
--
-- The slug behind the Share button on an artist page. Null rather than an
-- exception when the caller is not a member or the artist has no active link:
-- a Share button that cannot work should not render, and that is a normal
-- state, not a failure.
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
  'The active artist link slug for p_artist_id, or null. Members only; null is the normal answer for a non-member.';

revoke all on function public.artist_share_slug(uuid) from public;
revoke all on function public.artist_share_slug(uuid) from anon;
grant execute on function public.artist_share_slug(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- create_campaign_link()
--
-- A campaign link belongs to the campus, not to the manager who made it:
-- owner_id is the manager, but the link keeps working if they leave, because
-- the count is what matters and the owner is only used for self-referral.
--
-- p_max_joins is optional and falls back to campaign_default_max_joins. That
-- default exists in app_settings and was previously unreachable: the function
-- demanded an explicit number, so "campaign links default to 500" was a fact
-- the database stored and no code path used.
--
-- A reserved slug is REFUSED here rather than suffixed. An artist never chose
-- their slug, so quietly appending three characters is the kind thing to do
-- (0016); a manager typed this one deliberately and needs to be told the word
-- is not available, not handed a link they did not ask for.
--
-- A duplicate slug raises 23505 rather than a custom code. The app can tell
-- the manager "that slug is taken" from the constraint name, and inventing a
-- code for it would hide which constraint fired.
--
-- ---- the narrowed link row ------------------------------------------------
--
-- This function and the two setters below all return the same seven columns:
--
--   id, slug, kind, label, max_joins, active, updated_at
--
-- which is referral_links minus owner_id, updated_by and created_at. An
-- earlier draft returned `public.referral_links`, the whole row. That was
-- wrong twice over: updated_by is the id of the manager who last touched the
-- link, and owner_id is the id of the member or artist who owns it, so a
-- manager flipping a switch on somebody's member link got back that person's
-- profile id. list_links() has always omitted both; these now match it.
--
-- The row is still read in full into a %rowtype inside each function, because
-- that is how UPDATE ... RETURNING reports whether it matched anything. It
-- simply never leaves.
--
-- One trap for whoever edits these next: `returns table (...)` declares those
-- seven names as variables inside the body, so a bare `where id = p_link_id`
-- is an ambiguous reference and fails at RUN time, not at CREATE time. Every
-- column reference below is therefore alias-qualified, the same way
-- list_links() qualifies everything to `t.`.
-- ---------------------------------------------------------------------------
create or replace function public.create_campaign_link(
  p_label text,
  p_slug text,
  p_max_joins integer default null
)
returns table (
  id uuid,
  slug text,
  kind text,
  label text,
  max_joins integer,
  active boolean,
  updated_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_label text := btrim(coalesce(p_label, ''));
  v_slug text := lower(btrim(coalesce(p_slug, '')));
  v_cap integer := p_max_joins;
  v_link public.referral_links%rowtype;
begin
  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  if v_cap is null then
    select s.campaign_default_max_joins into v_cap
      from public.app_settings s where s.id;
  end if;

  -- Validated here as well as by the table's check constraints: a manager
  -- typing a bad label deserves "check the label", not a 23514 naming a
  -- constraint they cannot see.
  if char_length(v_label) not between 1 and 60
     or v_label ~ '[[:cntrl:]]'
     or v_slug !~ '^[a-z0-9][a-z0-9-]{1,30}$'
     or v_cap is null
     or v_cap < 1
     or v_cap > 5000 then
    raise exception 'invalid_link' using errcode = 'P0029';
  end if;

  if public.slug_is_reserved(v_slug) then
    raise exception 'slug_reserved' using errcode = 'P0033';
  end if;

  -- updated_by and updated_at are filled at creation, not left null: for a
  -- campaign link "who last touched this" starts as "who created it", and a
  -- manager should not be able to produce a link that points at nobody.
  insert into public.referral_links (
    slug, kind, label, owner_id, max_joins, updated_by, updated_at
  )
  values (
    v_slug, 'campaign', v_label, (select auth.uid()), v_cap,
    (select auth.uid()), now()
  )
  returning * into v_link;

  return query
    select v_link.id, v_link.slug, v_link.kind, v_link.label,
           v_link.max_joins, v_link.active, v_link.updated_at;
end;
$$;

comment on function public.create_campaign_link(text, text, integer) is
  'Managers only. Creates a campus link; p_max_joins defaults to campaign_default_max_joins. Records the creating manager in updated_by, which it does not return. Refuses a reserved slug; a duplicate raises 23505.';

revoke all on function public.create_campaign_link(text, text, integer) from public;
revoke all on function public.create_campaign_link(text, text, integer) from anon;
grant execute on function public.create_campaign_link(text, text, integer) to authenticated;

-- ---------------------------------------------------------------------------
-- set_link_active()
--
-- The switch on the admin row. Off is the kill switch: referral_link_status()
-- reports 'closed' immediately, and redeem_referral() refuses.
-- ---------------------------------------------------------------------------
create or replace function public.set_link_active(
  p_link_id uuid,
  p_active boolean
)
returns table (
  id uuid,
  slug text,
  kind text,
  label text,
  max_joins integer,
  active boolean,
  updated_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_link public.referral_links%rowtype;
begin
  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  if p_active is null then
    raise exception 'invalid_link' using errcode = 'P0029';
  end if;

  update public.referral_links as l
     set active     = p_active,
         updated_by = (select auth.uid()),
         updated_at = now()
   where l.id = p_link_id
  returning l.* into v_link;

  if v_link.id is null then
    raise exception 'link_not_found' using errcode = 'P0028';
  end if;

  return query
    select v_link.id, v_link.slug, v_link.kind, v_link.label,
           v_link.max_joins, v_link.active, v_link.updated_at;
end;
$$;

comment on function public.set_link_active(uuid, boolean) is
  'Managers only. Switching a link off makes referral_link_status() report closed and redeem_referral() refuse. Records the caller in updated_by, which it does not return.';

revoke all on function public.set_link_active(uuid, boolean) from public;
revoke all on function public.set_link_active(uuid, boolean) from anon;
grant execute on function public.set_link_active(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- set_link_cap()
--
-- One link's ceiling, independent of the kind default. This is the escape
-- hatch for the case update_limits() cannot express: an artist with a real
-- following needs 400 places while every other artist link stays at 150.
--
-- A cap set here is NOT a default, so update_limits() will not overwrite it:
-- the propagation below only touches links still sitting on the old default
-- value, and a hand-set number is by definition not that. Setting a cap to the
-- current default is therefore indistinguishable from never having touched it,
-- which is the one rough edge of keeping this in a single column.
-- ---------------------------------------------------------------------------
create or replace function public.set_link_cap(
  p_link_id uuid,
  p_max_joins integer
)
returns table (
  id uuid,
  slug text,
  kind text,
  label text,
  max_joins integer,
  active boolean,
  updated_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_link public.referral_links%rowtype;
begin
  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  if p_max_joins is null or p_max_joins not between 1 and 5000 then
    raise exception 'invalid_link' using errcode = 'P0029';
  end if;

  update public.referral_links as l
     set max_joins  = p_max_joins,
         updated_by = (select auth.uid()),
         updated_at = now()
   where l.id = p_link_id
  returning l.* into v_link;

  if v_link.id is null then
    raise exception 'link_not_found' using errcode = 'P0028';
  end if;

  return query
    select v_link.id, v_link.slug, v_link.kind, v_link.label,
           v_link.max_joins, v_link.active, v_link.updated_at;
end;
$$;

comment on function public.set_link_cap(uuid, integer) is
  'Managers only. One link''s ceiling, 1 to 5000. A hand-set cap is not a default, so update_limits() leaves it alone. Records the caller in updated_by, which it does not return.';

revoke all on function public.set_link_cap(uuid, integer) from public;
revoke all on function public.set_link_cap(uuid, integer) from anon;
grant execute on function public.set_link_cap(uuid, integer) to authenticated;

-- ---------------------------------------------------------------------------
-- list_links()
--
-- The admin table. Sorted by active joiners, because a link that produced
-- listeners is the one worth looking at; ties fall back to newest.
--
-- 200 rows is a display cap, not a security boundary: the whole campus has a
-- few hundred links at most, and a manager scrolling further than that is
-- looking at the wrong screen.
--
-- updated_at is returned so the screen can show that somebody has made a
-- decision about a link; updated_by is not, because it names a person. A null
-- updated_at means nobody has touched the link since it was created.
-- ---------------------------------------------------------------------------
create or replace function public.list_links(p_kind text default null)
returns table (
  id uuid,
  slug text,
  kind text,
  label text,
  joins integer,
  active_7d integer,
  max_joins integer,
  active boolean,
  updated_at timestamptz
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
    select t.id, t.slug, t.kind, t.label, t.joins, t.active_7d, t.max_joins,
           t.active, t.updated_at
      from (
        select l.id,
               l.slug,
               l.kind,
               l.label,
               l.max_joins,
               l.active,
               l.created_at,
               l.updated_at,
               (select count(*)::integer
                  from public.profiles p
                 where p.referred_by_link = l.id) as joins,
               (select count(*)::integer
                  from public.profiles p
                 where p.referred_by_link = l.id
                   and exists (
                     select 1
                       from public.track_plays tp
                      where tp.user_id = p.id
                        and tp.played_at >= p.created_at
                        and tp.played_at <= p.created_at + interval '7 days'
                   )) as active_7d
          from public.referral_links l
         where p_kind is null or l.kind = p_kind
      ) t
     order by t.active_7d desc, t.created_at desc
     limit 200;
end;
$$;

comment on function public.list_links(text) is
  'Managers only. Up to 200 links with counts and last-changed time, newest first among equals. Never returns who joined, who owns a link, or who changed it.';

revoke all on function public.list_links(text) from public;
revoke all on function public.list_links(text) from anon;
grant execute on function public.list_links(text) to authenticated;

-- ---------------------------------------------------------------------------
-- update_limits()
--
-- Admin only. Every field is checked against the same range as the table's
-- constraint before the update, so a typo produces 'invalid_limit' rather than
-- a 23514 naming app_settings_max_members_range.
--
-- p_signups_open is the one nullable argument: null means "leave the switch
-- alone", which lets an admin change a ceiling without reopening signups by
-- accident.
--
-- Changing a kind's default ALSO rewrites the existing links of that kind that
-- are still on the old default. Without that, raising the member cap from 25
-- to 40 would apply to people who join tomorrow and to nobody who is already
-- here — the admin would have changed a number and watched nothing happen,
-- then gone looking for a way to fix 300 links by hand.
--
-- Links whose cap was set deliberately with set_link_cap() are left alone,
-- because their max_joins no longer equals the old default. Campaign links are
-- never propagated to at all: campaign_default_max_joins is the value a NEW
-- campaign link starts at, and a running campaign's ceiling is a decision
-- somebody made about that campaign.
--
-- The propagation deliberately does NOT touch updated_by or updated_at. Those
-- columns mean "somebody made a decision about this one link", and stamping
-- them across three hundred rows would destroy exactly that signal. This
-- change is recorded where it was actually made: app_settings.updated_at.
-- ---------------------------------------------------------------------------
create or replace function public.update_limits(
  p_signups_open boolean,
  p_max_members integer,
  p_max_joins_per_day integer,
  p_member_link_max_joins integer,
  p_artist_link_max_joins integer,
  p_campaign_default_max_joins integer
)
returns public.app_settings
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old public.app_settings%rowtype;
  v_row public.app_settings%rowtype;
begin
  if not public.is_admin() then
    raise exception 'admin_only' using errcode = 'P0027';
  end if;

  if p_max_members is null or p_max_members not between 1 and 5000
     or p_max_joins_per_day is null or p_max_joins_per_day not between 1 and 2000
     or p_member_link_max_joins is null or p_member_link_max_joins not between 1 and 5000
     or p_artist_link_max_joins is null or p_artist_link_max_joins not between 1 and 5000
     or p_campaign_default_max_joins is null
     or p_campaign_default_max_joins not between 1 and 5000 then
    raise exception 'invalid_limit' using errcode = 'P0029';
  end if;

  -- The old defaults are what identifies a link that was never customised, so
  -- they have to be read before the row is overwritten.
  select * into v_old from public.app_settings s where s.id;

  update public.app_settings
     set signups_open               = coalesce(p_signups_open, signups_open),
         max_members                = p_max_members,
         max_joins_per_day          = p_max_joins_per_day,
         member_link_max_joins      = p_member_link_max_joins,
         artist_link_max_joins      = p_artist_link_max_joins,
         campaign_default_max_joins = p_campaign_default_max_joins,
         updated_at                 = now()
   where id
  returning * into v_row;

  if p_member_link_max_joins <> v_old.member_link_max_joins then
    update public.referral_links
       set max_joins = p_member_link_max_joins
     where kind = 'member'
       and max_joins = v_old.member_link_max_joins;
  end if;

  if p_artist_link_max_joins <> v_old.artist_link_max_joins then
    update public.referral_links
       set max_joins = p_artist_link_max_joins
     where kind = 'artist'
       and max_joins = v_old.artist_link_max_joins;
  end if;

  return v_row;
end;
$$;

comment on function public.update_limits(boolean, integer, integer, integer, integer, integer) is
  'Admins only. Validates every ceiling, then propagates a changed member or artist default to the links still on the old one. Null p_signups_open leaves the switch unchanged.';

revoke all on function public.update_limits(boolean, integer, integer, integer, integer, integer) from public;
revoke all on function public.update_limits(boolean, integer, integer, integer, integer, integer) from anon;
grant execute on function public.update_limits(boolean, integer, integer, integer, integer, integer) to authenticated;

-- ---------------------------------------------------------------------------
-- set_terms_version()
--
-- Admin only, and separate from update_limits() on purpose: bumping this
-- sends every member back through the consent interstitial, which is not
-- something to do by accident while raising a cap.
--
-- It exists so that publishing the lawyer-reviewed text is not a trip to the
-- SQL editor every time the wording changes.
-- ---------------------------------------------------------------------------
create or replace function public.set_terms_version(p_terms_version text)
returns public.app_settings
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_version text := btrim(coalesce(p_terms_version, ''));
  v_row public.app_settings%rowtype;
begin
  if not public.is_admin() then
    raise exception 'admin_only' using errcode = 'P0027';
  end if;

  if char_length(v_version) not between 1 and 40
     or v_version ~ '[[:cntrl:]]' then
    raise exception 'invalid_terms_version' using errcode = 'P0032';
  end if;

  update public.app_settings
     set terms_version = v_version,
         updated_at    = now()
   where id
  returning * into v_row;

  return v_row;
end;
$$;

comment on function public.set_terms_version(text) is
  'Admins only. Changing this forces every member through the terms interstitial again, so it is deliberately not part of update_limits().';

revoke all on function public.set_terms_version(text) from public;
revoke all on function public.set_terms_version(text) from anon;
grant execute on function public.set_terms_version(text) to authenticated;
