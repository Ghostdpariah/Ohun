-- M2 follow-up: distinguish a chosen display name from the generated one.
--
-- redeem_invite() fills display_name with a readable form of the email local
-- part so the column is never empty. That value is scaffolding, not a name the
-- person chose, and it must never be shown to anyone — including themselves.
--
-- display_name_set is that distinction. It starts false and is flipped by the
-- trigger below the moment display_name actually changes. The column is NOT
-- granted to authenticated: a client can only write display_name, and the
-- trigger decides the flag. Granting it would let someone mark the generated
-- name as "chosen" and surface it.
--
-- Backfill note: this assumes no profiles have been created yet. If some have,
-- mark the ones whose name was deliberately chosen:
--   update public.profiles set display_name_set = true
--   where display_name <> 'New listener';

alter table public.profiles
  add column if not exists display_name_set boolean not null default false;

comment on column public.profiles.display_name_set is
  'False until the person picks their own name. While false, display_name must never be rendered.';

-- ---------------------------------------------------------------------------
-- The only writer of display_name_set. SECURITY DEFINER so it can touch a
-- column the client cannot, and pinned so it cannot be hijacked.
--
-- It sets the flag on any UPDATE that touches display_name, not only when the
-- value actually changes: someone whose generated name happens to match what
-- they type would otherwise be stuck on the name step forever.
-- ---------------------------------------------------------------------------
create or replace function public.mark_display_name_set()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.display_name_set := true;
  return new;
end;
$$;

revoke all on function public.mark_display_name_set() from public;
revoke all on function public.mark_display_name_set() from anon, authenticated;

drop trigger if exists profiles_display_name_set_trg on public.profiles;

create trigger profiles_display_name_set_trg
  before update of display_name on public.profiles
  for each row
  execute function public.mark_display_name_set();
