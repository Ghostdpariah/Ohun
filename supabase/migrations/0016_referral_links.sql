-- Referral links, step 1: the tables and the two triggers that fill them.
--
-- A referral link is a slug somebody can hand out. There are three kinds:
--
--   member    one per member, created by a trigger, so every person has
--             something to share without asking anyone
--   artist    one per artist, derived from their name, created by a trigger
--   campaign  created by a manager, for a link that belongs to the campus
--             rather than to a person
--
-- Everything here is counts-only by construction. Nothing in this schema
-- records who joined through a link in a way a link owner can read: joins are
-- counted by joining profiles.referred_by_link, and the functions that expose
-- them (0018) return integers.
--
-- redeem_invite() and public.invites are deliberately untouched. They remain
-- the fallback for a code an admin makes by hand, and 0016 does not change
-- their behaviour — a member created by a code still gets a member link,
-- because the trigger does not care how the profile arrived.

-- ---------------------------------------------------------------------------
-- app_settings: one row, read by every cap check.
--
-- The primary key is a boolean that must be true, which is the cheapest way to
-- say "there is exactly one row" without a trigger to enforce it.
--
-- No client access at all. Managers read the row through get_limits() and
-- admins change it through update_limits() or set_terms_version() (both 0018),
-- which validate every field; nobody writes this table directly.
-- ---------------------------------------------------------------------------
create table if not exists public.app_settings (
  id boolean primary key default true,
  signups_open boolean not null default true,
  max_members integer not null default 600,
  max_joins_per_day integer not null default 150,
  member_link_max_joins integer not null default 25,
  artist_link_max_joins integer not null default 150,
  campaign_default_max_joins integer not null default 500,
  -- The version of the Terms and Privacy text currently in force. Consent is
  -- only accepted against this exact string (0017), so a client holding a
  -- stale page cannot record an acceptance of text nobody showed it.
  terms_version text not null default '2026-11-draft',
  updated_at timestamptz not null default now(),
  constraint app_settings_singleton check (id),
  constraint app_settings_max_members_range check (max_members between 1 and 5000),
  constraint app_settings_daily_range check (max_joins_per_day between 1 and 2000),
  constraint app_settings_member_cap check (member_link_max_joins > 0),
  constraint app_settings_artist_cap check (artist_link_max_joins > 0),
  constraint app_settings_campaign_cap check (campaign_default_max_joins > 0),
  constraint app_settings_terms_version_shape
    check (terms_version = btrim(terms_version)
           and char_length(terms_version) between 1 and 40
           and terms_version !~ '[[:cntrl:]]')
);

comment on table public.app_settings is
  'Singleton. No client grants; read through get_limits() and written only through update_limits() and set_terms_version().';
comment on column public.app_settings.terms_version is
  'The only version string consent may be recorded against. Bumping it forces every member through the terms interstitial again.';

insert into public.app_settings (id) values (true)
on conflict (id) do nothing;

alter table public.app_settings enable row level security;

revoke all on table public.app_settings from anon;
revoke all on table public.app_settings from authenticated;
revoke all on table public.app_settings from public;

-- ---------------------------------------------------------------------------
-- referral_links
--
-- slug is the only thing that reaches a browser. It is constrained to a shape
-- that cannot be confused with anything else in a URL: lowercase alphanumerics
-- and hyphens, starting with an alphanumeric, 2 to 31 characters.
--
-- owner_id is nullable and ON DELETE SET NULL because a campaign link belongs
-- to the campus, not to the manager who happened to create it. A member or
-- artist link always has an owner, but that is a rule the trigger keeps, not
-- something the column can express without blocking campaigns.
--
-- owner_id points at profiles.id, and artists.id is itself a reference to
-- profiles.id (0009), so an artist link and its owner's member link share the
-- same owner_id and are told apart by `kind`.
-- ---------------------------------------------------------------------------
create table if not exists public.referral_links (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  kind text not null,
  label text not null,
  owner_id uuid references public.profiles (id) on delete set null,
  active boolean not null default true,
  max_joins integer not null,
  created_at timestamptz not null default now(),
  -- Who last changed this link, and when. set_link_active(), set_link_cap()
  -- and create_campaign_link() (0018) write both; nothing else does.
  --
  -- Null for a member or artist link that a trigger created and nobody has
  -- touched since, which is the normal state for almost every link. A campaign
  -- link records its creating manager from the moment it exists, because
  -- create_campaign_link() fills these too.
  --
  -- ON DELETE SET NULL so a link outlives the manager who last touched it,
  -- for the same reason owner_id does.
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz,
  constraint referral_links_slug_shape
    check (slug ~ '^[a-z0-9][a-z0-9-]{1,30}$'),
  constraint referral_links_kind_known
    check (kind in ('member', 'artist', 'campaign')),
  constraint referral_links_label_length
    check (char_length(label) between 1 and 60),
  constraint referral_links_label_no_control
    check (label !~ '[[:cntrl:]]'),
  constraint referral_links_max_joins_positive
    check (max_joins > 0)
);

comment on table public.referral_links is
  'Invite links. slug is the only column that reaches a client; counts are computed from profiles.referred_by_link.';
comment on column public.referral_links.updated_by is
  'The manager who last changed this link. A person''s id: it never leaves the database. The three functions that write it return a narrowed row, and list_links() returns updated_at only.';
comment on column public.referral_links.updated_at is
  'When this link was last changed by a manager. Null means nobody has touched it since the trigger created it.';

-- my_member_link() and my_artist_link() (0018) look a link up by its owner.
create index if not exists referral_links_owner_idx
  on public.referral_links (owner_id);
-- list_links(p_kind) filters by kind.
create index if not exists referral_links_kind_idx
  on public.referral_links (kind);

-- An earlier draft of this file added a partial index on (slug) where active.
-- It was redundant: `slug` is already UNIQUE, so the unique index serves every
-- lookup by slug, and the partial copy only added write cost. Dropped here so
-- a database that ran that draft does not keep it.
drop index if exists public.referral_links_active_slug_idx;

alter table public.referral_links enable row level security;

-- No policies, and no grants: every read goes through referral_link_status()
-- or one of the count functions, which decide what a caller may see.
revoke all on table public.referral_links from anon;
revoke all on table public.referral_links from authenticated;
revoke all on table public.referral_links from public;

-- ---------------------------------------------------------------------------
-- profiles: how someone joined, and what they agreed to.
--
-- None of these are writable by a client. The table-level UPDATE grant covers
-- only display_name, genres, intents and photo_visibility (0001, 0006), and
-- these columns are deliberately not added to it — is_manager in particular
-- must never be settable from a session, for the same reason is_admin is not.
--
-- The consent columns are nullable because every member who existed before
-- this migration has nothing to put in them. accept_terms() (0017) is how
-- those rows get filled; redeem_referral() fills them at the moment of joining.
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists referred_by_link uuid
    references public.referral_links (id) on delete set null,
  add column if not exists age_confirmed_at timestamptz,
  add column if not exists terms_accepted_at timestamptz,
  add column if not exists terms_version text,
  add column if not exists is_manager boolean not null default false;

comment on column public.profiles.referred_by_link is
  'The link this member joined through. Null for invite-code members and for a self-referral. Never exposed to the link owner — only counted.';
comment on column public.profiles.is_manager is
  'May create and switch campaign links. Never settable by the application; promote with set_manager() (step 2) or by hand in the SQL editor.';
comment on column public.profiles.terms_version is
  'Which version of the terms was accepted. Recorded with terms_accepted_at so a later change to the text is distinguishable.';

create index if not exists profiles_referred_by_idx
  on public.profiles (referred_by_link);

-- The daily cap counts the profiles created since the start of the current
-- Africa/Lagos day. Both callers (0017) express that as a half-open range on
-- created_at — `>= lagos_day_start() and < + 1 day` — rather than as a cast to
-- ::date, so this index is usable. Wrapping the column in an expression would
-- make it dead weight.
create index if not exists profiles_created_at_idx
  on public.profiles (created_at);

-- ---------------------------------------------------------------------------
-- Slug helpers
--
-- None of these are client-callable. slugify() in particular would let a
-- caller probe the exact transformation used to build artist slugs, and
-- random_slug() is a generator a client has no business invoking at all.
-- ---------------------------------------------------------------------------

-- 32 characters, no lookalikes: l, o, 0 and 1 are absent, so a slug read aloud
-- or copied by hand does not turn into a different link.
create or replace function public.random_slug(p_length integer)
returns text
language sql
volatile
set search_path = ''
as $$
  select string_agg(
           substr(
             'abcdefghijkmnpqrstuvwxyz23456789',
             (get_byte(extensions.gen_random_bytes(1), 0) % 32) + 1,
             1
           ),
           ''
         )
  from generate_series(1, greatest(p_length, 1));
$$;

comment on function public.random_slug(integer) is
  'Random lowercase-alphanumeric slug body. 32 unambiguous characters; 256 % 32 = 0 so the modulo is unbiased. Not client-callable.';

revoke all on function public.random_slug(integer) from public;
revoke all on function public.random_slug(integer) from anon, authenticated;

-- "Kemi O." -> "kemi-o"; anything that is not a-z0-9 collapses to one hyphen.
-- Returns 'artist' rather than an empty string so the result is always a legal
-- slug start. 'artist' is itself reserved below, so a name that slugifies to
-- nothing always ends up with a suffix rather than owning the bare word.
create or replace function public.slugify(p_text text)
returns text
language sql
immutable
set search_path = ''
as $$
  select coalesce(
           nullif(
             btrim(
               regexp_replace(lower(coalesce(p_text, '')), '[^a-z0-9]+', '-', 'g'),
               '-'
             ),
             ''
           ),
           'artist'
         );
$$;

comment on function public.slugify(text) is
  'Lowercases and hyphenates for use as a slug base. Not unique — callers add a suffix on conflict. Not client-callable.';

revoke all on function public.slugify(text) from public;
revoke all on function public.slugify(text) from anon, authenticated;

-- ---------------------------------------------------------------------------
-- slug_is_reserved()
--
-- Words no link may own outright. Three reasons they are on the list:
--
--   * route names (join, terms, privacy, invite, admin, api, app, www) would
--     read as part of the site's own structure rather than as somebody's link
--   * identity words (campus, oau, ohun, official, team, support, help) would
--     imply the link comes from us, which for an artist link it does not
--   * 'artist' is slugify()'s fallback, so without it the first person whose
--     name slugifies to nothing would own the bare word for everyone after
--
-- A reserved word is never rejected outright — an artist is not told their
-- name is unusable. It only loses the bare slug and gets a random suffix, and
-- every suffixed candidate contains a hyphen, a shape no reserved word has.
-- ---------------------------------------------------------------------------
create or replace function public.slug_is_reserved(p_slug text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select lower(btrim(coalesce(p_slug, ''))) = any (array[
    'admin', 'api', 'app', 'artist', 'campus', 'help', 'invite', 'join',
    'oau', 'official', 'ohun', 'privacy', 'support', 'team', 'terms', 'www'
  ]);
$$;

comment on function public.slug_is_reserved(text) is
  'True for a word no link may own as its bare slug: route names, identity words, and slugify()''s fallback.';

revoke all on function public.slug_is_reserved(text) from public;
revoke all on function public.slug_is_reserved(text) from anon, authenticated;

-- ---------------------------------------------------------------------------
-- new_member_slug() / new_artist_slug()
--
-- One generator per kind, called by the triggers AND by the backfill at the
-- end of this file. An earlier draft inlined both loops in both places; the
-- guards below then had to be written four times, which is exactly how two
-- copies drift apart.
-- ---------------------------------------------------------------------------
create or replace function public.new_member_slug()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_slug text;
  v_attempt integer := 0;
begin
  loop
    v_attempt := v_attempt + 1;
    v_slug := public.random_slug(8);

    -- The reserved check cannot currently fire: random_slug()'s alphabet omits
    -- l and o, every member slug is exactly 8 characters, and each reserved
    -- word either contains one of those letters or is not 8 long. It is here
    -- because that argument rests on two constants that may change, and a
    -- member link quietly becoming /join/official is not a failure anyone
    -- would notice.
    if not public.slug_is_reserved(v_slug)
       and not exists (
         select 1 from public.referral_links l where l.slug = v_slug
       ) then
      return v_slug;
    end if;

    -- 32^8 is 1.1e12; twenty collisions in a row means something is wrong with
    -- the generator, not with luck.
    if v_attempt >= 20 then
      raise exception 'slug_generation_failed' using errcode = 'P0025';
    end if;
  end loop;
end;
$$;

comment on function public.new_member_slug() is
  'An unused, unreserved 8-character random slug. Raises slug_generation_failed (P0025) after 20 collisions.';

revoke all on function public.new_member_slug() from public;
revoke all on function public.new_member_slug() from anon, authenticated;

-- A readable slug matters for an artist: it is what goes on a poster. When the
-- base is taken or reserved the base is kept and a three-character suffix is
-- appended, which stays readable ("kemi-o-7xk") in a way a fully random slug
-- would not.
create or replace function public.new_artist_slug(p_name text)
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_base text;
  v_stem text;
  v_slug text;
  v_attempt integer := 0;
begin
  v_base := left(public.slugify(p_name), 30);

  -- A one-character base cannot satisfy ^[a-z0-9][a-z0-9-]{1,30}$.
  if char_length(v_base) < 2 then
    v_base := left(v_base || 'ohun', 30);
  end if;

  -- The bare base is only offered when it is neither reserved nor taken.
  if not public.slug_is_reserved(v_base)
     and not exists (
       select 1 from public.referral_links l where l.slug = v_base
     ) then
    return v_base;
  end if;

  -- 26 + 1 + 3 = 30, inside the 31-character limit. rtrim keeps the truncation
  -- from leaving a trailing hyphen and producing "kemi--7xk".
  v_stem := rtrim(left(v_base, 26), '-');

  loop
    v_attempt := v_attempt + 1;
    v_slug := v_stem || '-' || public.random_slug(3);

    if not exists (
      select 1 from public.referral_links l where l.slug = v_slug
    ) then
      return v_slug;
    end if;

    if v_attempt >= 20 then
      raise exception 'slug_generation_failed' using errcode = 'P0025';
    end if;
  end loop;
end;
$$;

comment on function public.new_artist_slug(text) is
  'A readable slug from an artist name. The bare base only when it is free and not reserved; otherwise base plus a three-character suffix.';

revoke all on function public.new_artist_slug(text) from public;
revoke all on function public.new_artist_slug(text) from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Trigger: every profile gets a member link.
--
-- The label is the literal word "Member", not the display name: a member link
-- must never reveal a name to the person opening it, and the status function
-- returns "a member" for this kind regardless. Keeping the name out of the row
-- means it cannot leak through a future query either.
-- ---------------------------------------------------------------------------
create or replace function public.create_member_link()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cap integer;
begin
  select s.member_link_max_joins into v_cap
    from public.app_settings s where s.id;
  v_cap := coalesce(v_cap, 25);

  insert into public.referral_links (slug, kind, label, owner_id, max_joins)
  values (public.new_member_slug(), 'member', 'Member', new.id, v_cap);

  return new;
end;
$$;

comment on function public.create_member_link() is
  'AFTER INSERT ON profiles. Gives every member a link; label is the literal "Member" so no name can leak.';

revoke all on function public.create_member_link() from public;
revoke all on function public.create_member_link() from anon, authenticated;

drop trigger if exists profiles_create_member_link on public.profiles;
create trigger profiles_create_member_link
  after insert on public.profiles
  for each row
  execute function public.create_member_link();

-- ---------------------------------------------------------------------------
-- Trigger: every artist gets an artist link, derived from their name.
-- ---------------------------------------------------------------------------
create or replace function public.create_artist_link()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cap integer;
begin
  select s.artist_link_max_joins into v_cap
    from public.app_settings s where s.id;
  v_cap := coalesce(v_cap, 150);

  insert into public.referral_links (slug, kind, label, owner_id, max_joins)
  values (
    public.new_artist_slug(new.artist_name),
    'artist',
    left(new.artist_name, 60),
    new.id,
    v_cap
  );

  return new;
end;
$$;

comment on function public.create_artist_link() is
  'AFTER INSERT ON artists. Slug derived from artist_name, with a short suffix when the base is taken or reserved.';

revoke all on function public.create_artist_link() from public;
revoke all on function public.create_artist_link() from anon, authenticated;

drop trigger if exists artists_create_artist_link on public.artists;
create trigger artists_create_artist_link
  after insert on public.artists
  for each row
  execute function public.create_artist_link();

-- ---------------------------------------------------------------------------
-- Backfill
--
-- Members and artists who existed before this migration have no link, and the
-- triggers only fire on INSERT. This walks both tables once, through the same
-- two generators the triggers use, so a backfilled slug is indistinguishable
-- from a triggered one. It runs as the migration owner, so it can write
-- referral_links directly.
-- ---------------------------------------------------------------------------
do $$
declare
  v_row record;
  v_member_cap integer;
  v_artist_cap integer;
begin
  select s.member_link_max_joins, s.artist_link_max_joins
    into v_member_cap, v_artist_cap
    from public.app_settings s where s.id;

  v_member_cap := coalesce(v_member_cap, 25);
  v_artist_cap := coalesce(v_artist_cap, 150);

  for v_row in
    select p.id
      from public.profiles p
     where not exists (
       select 1 from public.referral_links l
        where l.owner_id = p.id and l.kind = 'member'
     )
  loop
    insert into public.referral_links (slug, kind, label, owner_id, max_joins)
    values (public.new_member_slug(), 'member', 'Member', v_row.id, v_member_cap);
  end loop;

  for v_row in
    select a.id, a.artist_name
      from public.artists a
     where not exists (
       select 1 from public.referral_links l
        where l.owner_id = a.id and l.kind = 'artist'
     )
  loop
    insert into public.referral_links (slug, kind, label, owner_id, max_joins)
    values (
      public.new_artist_slug(v_row.artist_name),
      'artist',
      left(v_row.artist_name, 60),
      v_row.id,
      v_artist_cap
    );
  end loop;
end
$$;
