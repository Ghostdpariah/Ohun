-- M1: profiles, invite codes, membership helper.
--
-- Invites are the only way in. A profile row is created exactly once, by
-- public.redeem_invite() (see 0002), never by the client: there is deliberately
-- no INSERT policy on public.profiles.

-- generate_invite_code() needs gen_random_bytes().
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null,
  photo_url text,
  is_admin boolean not null default false,
  invited_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint profiles_display_name_length
    check (char_length(display_name) between 1 and 40)
);

comment on table public.profiles is
  'One row per authenticated user. Created only by redeem_invite().';

comment on column public.profiles.is_admin is
  'Never settable by the application: authenticated has no column privilege on it. Promote yourself with an UPDATE in the SQL editor; there is no auto-promotion of the first user.';

create table if not exists public.invites (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  -- Nullable on purpose: the first admin cannot exist before the first code.
  -- Bootstrap codes are created unowned from the SQL editor.
  created_by uuid references public.profiles (id) on delete set null,
  used_by uuid references public.profiles (id) on delete set null,
  used_at timestamptz,
  -- Starter codes seeded by hand. The app never creates these; codes issued by
  -- redeem_invite() are ordinary member invites and default to false.
  is_bootstrap boolean not null default false,
  created_at timestamptz not null default now(),
  constraint invites_code_uppercase check (code = upper(code)),
  -- used_at is the single source of truth for "spent": a row with a used_by but
  -- no timestamp is a bug, never a redeemable code.
  constraint invites_used_at_pair check (used_by is null or used_at is not null)
);

comment on table public.invites is
  'Single-use invite codes. Readable only by the person who created them.';

create index if not exists invites_created_by_idx on public.invites (created_by);
create index if not exists invites_used_by_idx on public.invites (used_by);
create index if not exists profiles_invited_by_idx on public.profiles (invited_by);

-- ---------------------------------------------------------------------------
-- Membership test.
--
-- SECURITY DEFINER so it can read profiles without recursing through that
-- table's own policies. Every policy added from M2 onwards must gate on this
-- rather than repeating `exists (select 1 from profiles ...)`.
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
  );
$$;

comment on function public.is_member() is
  'True when the caller has a profile row. Use in every future table policy.';

revoke all on function public.is_member() from public;
grant execute on function public.is_member() to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Code generator: OHUN-XXXX-XXXX-XXXX, 12 characters drawn from a 32-character
-- unambiguous alphabet (no I, O, 0, 1) using gen_random_bytes().
--
-- 256 is an exact multiple of 32, so `byte % 32` is uniform — no modulo bias.
-- ---------------------------------------------------------------------------
create or replace function public.generate_invite_code()
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  random_bytes bytea;
  candidate text;
  attempt int;
  position int;
begin
  for attempt in 1..12 loop
    random_bytes := extensions.gen_random_bytes(12);
    candidate := 'OHUN-';

    for position in 0..11 loop
      if position > 0 and position % 4 = 0 then
        candidate := candidate || '-';
      end if;

      candidate := candidate
        || substr(alphabet, (get_byte(random_bytes, position) % 32) + 1, 1);
    end loop;

    if not exists (select 1 from public.invites where code = candidate) then
      return candidate;
    end if;
  end loop;

  raise exception 'could not generate a unique invite code'
    using errcode = 'P0001';
end;
$$;

revoke all on function public.generate_invite_code() from public;
revoke all on function public.generate_invite_code() from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.invites enable row level security;

-- A user reads and updates only their own profile.
drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own
  on public.profiles
  for select
  to authenticated
  using (id = (select auth.uid()));

drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own
  on public.profiles
  for update
  to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- No INSERT policy: profiles are created by redeem_invite() only.
-- No DELETE policy: account deletion is out of scope for M1.

-- A user sees only the invites they created.
drop policy if exists invites_select_own on public.invites;
create policy invites_select_own
  on public.invites
  for select
  to authenticated
  using (created_by = (select auth.uid()));

-- No INSERT/UPDATE/DELETE policies: codes are issued by redeem_invite()
-- and consumed by it, so a client can never mint or burn a code directly.

-- ---------------------------------------------------------------------------
-- Grants.
--
-- Supabase's default privileges grant ALL on new tables in public, so every
-- role is stripped first and only what the app needs is granted back. Doing it
-- in this order is what stops a leftover table-wide UPDATE from surviving
-- alongside the column-level grant below.
-- ---------------------------------------------------------------------------
revoke all on table public.profiles from anon;
revoke all on table public.profiles from authenticated;

revoke all on table public.invites from anon;
revoke all on table public.invites from authenticated;

grant select on public.profiles to authenticated;

-- Column-level UPDATE: the RLS policy decides *which row*, these decide *which
-- columns*. A user can edit their name and photo but cannot set is_admin,
-- invited_by or id on themselves.
grant update (display_name, photo_url) on public.profiles to authenticated;

grant select on public.invites to authenticated;

-- No INSERT/UPDATE/DELETE grant on invites at all: codes are minted and
-- consumed only inside redeem_invite().
