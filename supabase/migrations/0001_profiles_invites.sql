-- M1: profiles and invite codes.
--
-- Invites are the only way in. A profile row is created exactly once, by
-- public.redeem_invite() (see 0002), never by the client: there is deliberately
-- no INSERT policy on public.profiles.

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null,
  photo_url text,
  is_admin boolean not null default false,
  invited_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);

comment on table public.profiles is
  'One row per authenticated user. Created only by redeem_invite().';

comment on column public.profiles.is_admin is
  'Never set by the application. Promote yourself with an UPDATE in the SQL editor; there is no auto-promotion of the first user.';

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
  constraint invites_used_pair check (
    (used_by is null and used_at is null)
    or (used_by is not null and used_at is not null)
  )
);

comment on table public.invites is
  'Single-use invite codes. Readable only by the person who created them.';

create index if not exists invites_created_by_idx on public.invites (created_by);
create index if not exists invites_used_by_idx on public.invites (used_by);
create index if not exists profiles_invited_by_idx on public.profiles (invited_by);

-- ---------------------------------------------------------------------------
-- Code generator. Ambiguous glyphs (I, O, 0, 1) are excluded so codes can be
-- read aloud. Format matches the placeholder in the signup design: OHUN-4F7K.
-- ---------------------------------------------------------------------------
create or replace function public.generate_invite_code()
returns text
language plpgsql
volatile
set search_path = public
as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  candidate text;
  attempt int;
  position int;
begin
  for attempt in 1..12 loop
    candidate := 'OHUN-';
    for position in 1..4 loop
      candidate := candidate
        || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
    end loop;

    if not exists (select 1 from public.invites where code = candidate) then
      return candidate;
    end if;
  end loop;

  raise exception 'could not generate a unique invite code'
    using errcode = 'P0001';
end;
$$;

-- Only the redeem function and the seed need this.
revoke all on function public.generate_invite_code() from public, anon, authenticated;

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

grant select, update on public.profiles to authenticated;
grant select on public.invites to authenticated;

-- anon never reads either table. RLS already denies it; the explicit revoke
-- makes the intent survive any change to default privileges.
revoke all on table public.profiles from anon;
revoke all on table public.invites from anon;
