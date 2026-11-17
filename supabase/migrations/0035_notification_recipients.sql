-- Who is told when an artist application or a new report arrives.
--
-- WRITTEN 2026-11-17. NOT APPLIED. For review. The app does not call anything
-- here yet: the email code, the Team-page switch and their messages are written
-- after this is approved (docs/WORKFLOW.md), with test 22 run against it first.
--
-- WHAT CHANGES. Today both emails go to one address, APPLICATIONS_NOTIFY_EMAIL.
-- After this, they go to EVERY manager and admin, each of whom has an on/off
-- switch that ADMINS manage (a row on the Team page; a manager cannot see that
-- page, so a manager who wants out asks an admin). The old address stays as a
-- fallback in the app, used only when nobody has the switch on.
-- Owner emails (takedown, suspension, reversal) are not touched.
--
-- THE SWITCH IS ON BY DEFAULT, AND THAT IS A TABLE OF EXCEPTIONS. A row in
-- notification_opt_outs means "off"; no row means "on". So a person who is made a
-- manager next month is on without anybody remembering to switch them on, there
-- is nothing to backfill, and the old behaviour of "somebody is always told" is
-- the default. One switch per person, covering both kinds of email.
--
-- THE HARD PART, AND WHY THERE IS A KEY. The server action that sends the email
-- runs as the APPLICANT or the REPORTER: an ordinary member. The addresses live
-- in auth.users, which no client can read, and this app has no service_role key
-- by design. So the only way for that request to learn the recipients is a
-- SECURITY DEFINER function that an ordinary member can call. And the anon key
-- is public, so anybody who is a member could call it directly, from the
-- browser, without going near the app, and read every manager's and admin's
-- email. list_managers() is the one function that returns anybody's email and it
-- is admin-only on purpose; a recipients function open to members would undo that.
--
-- So notification_recipients(p_key) answers only when it is given the right KEY,
-- and the key is a server-only environment variable (NOTIFY_RECIPIENTS_KEY) that
-- never reaches a browser. The database stores only a SHA-256 hash of it
-- (private.notify_key), so a database dump does not contain the key. Without the
-- key the function raises notify_key_invalid (P0069) and returns nothing, and the
-- caller must also be a signed-in, un-suspended member.
--
-- ONE-TIME SETUP (a chore, written out in the report and in docs/PRE-BETA.md once
-- the app side lands). Nothing works until it is done; until then the app falls
-- back to APPLICATIONS_NOTIFY_EMAIL, so nobody is silently left unnotified:
--   1. Make a key and its hash on your own machine:
--        openssl rand -hex 32
--        printf %s 'THE-KEY-FROM-STEP-1' | shasum -a 256
--      The second command prints 64 hex characters followed by a dash.
--   2. Put the KEY (not the hash) in .env.local and in Vercel as
--      NOTIFY_RECIPIENTS_KEY. Server-only: no NEXT_PUBLIC_ prefix.
--   3. In the SQL editor, store the HASH (paste the 64 characters only):
--        insert into private.notify_key (key_hash)
--        values ('THE-64-HEX-CHARACTERS')
--        on conflict (singleton) do update
--          set key_hash = excluded.key_hash, updated_at = now();
-- Rotating the key is the same three steps. The key is never sent to the
-- database as a value by a script in this repo, and nothing here sets it.
--
-- WHO IS LEFT OUT, regardless of the switch: a SUSPENDED person (they cannot use
-- the app, so they cannot act on it) and anybody with no email on their account.
-- The result is capped at 50 addresses; this campus has a handful of managers.
--
-- WHAT THE KEY DOES NOT PROTECT AGAINST. Anybody who steals the key from the
-- server's environment AND is a signed-in member could read the addresses. That
-- is the same trust placed in RATE_LIMIT_PEPPER and in the Resend key, held in the
-- same place. There is no per-call rate limit on wrong keys: a 256-bit key cannot
-- be guessed, and a limiter would only be extra surface.
--
-- list_managers() gets one more column, `notifications`, so the Team page can draw
-- the switch from the same call that draws the rows. Changing the columns of a
-- function's result means dropping it and creating it again, which is done here
-- inside the transaction with the same grants. Adding a column does not break the
-- app as it stands: the code that reads it ignores a field it does not know.
--
-- ERROR CODES. P0069 to P0071 are new (P0068 was the last, 0034). This migration
-- uses the first two and 0036 uses P0071 (confirmation_required):
--   P0069 notify_key_invalid   wrong, empty or missing key
--   P0070 not_on_team          that member is not a manager or an admin, so there
--                              is no switch to set
-- and it reuses admin_only (P0027), invalid_email (P0029), no_such_member
-- (P0045) and not_a_member (P0031).

begin;

create schema if not exists private;

-- ---------------------------------------------------------------------------
-- The switch: a row means OFF.
--
-- No client grants and no policy: RLS is on and nothing can read or write it
-- except the two SECURITY DEFINER functions below (and list_managers()).
-- set_by is the admin who last turned the person off, for the day somebody asks
-- why they stopped getting the emails; it never leaves the database.
-- ---------------------------------------------------------------------------
create table if not exists public.notification_opt_outs (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  set_by uuid references public.profiles (id) on delete set null
);

comment on table public.notification_opt_outs is
  'A row means this manager or admin does NOT receive the artist-application and new-report emails. No row means they do. Written only by set_manager_notifications(). No client grants.';

alter table public.notification_opt_outs enable row level security;

revoke all on public.notification_opt_outs from public;
revoke all on public.notification_opt_outs from anon, authenticated;

-- ---------------------------------------------------------------------------
-- The key's hash. One row, enforced by the primary key on a constant.
-- ---------------------------------------------------------------------------
create table if not exists private.notify_key (
  singleton boolean primary key default true,
  key_hash text not null,
  updated_at timestamptz not null default now(),
  constraint notify_key_singleton check (singleton),
  constraint notify_key_hash_shape check (key_hash ~ '^[0-9a-f]{64}$')
);

comment on table private.notify_key is
  'SHA-256 (lowercase hex) of NOTIFY_RECIPIENTS_KEY. Set by hand in the SQL editor; no function writes it. notification_recipients() answers only when given a key that hashes to this.';

alter table private.notify_key enable row level security;

revoke all on private.notify_key from public;
revoke all on private.notify_key from anon, authenticated;

-- ---------------------------------------------------------------------------
-- notification_recipients(p_key)
--
-- The addresses for the next application or report email. Returns the email
-- column and nothing else: no name, no id, no role.
--
-- sha256(bytea) is built in (Postgres 11 and later), so this needs no extension
-- and no schema on the search path. The hash comparison is not constant-time,
-- which does not matter: what is compared is the hash of a 256-bit secret.
-- ---------------------------------------------------------------------------
create or replace function public.notification_recipients(p_key text)
returns table (email text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  if coalesce(p_key, '') = ''
     or not exists (
       select 1
         from private.notify_key k
        where k.key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex')
     ) then
    raise exception 'notify_key_invalid' using errcode = 'P0069';
  end if;

  return query
    select u.email::text
      from public.profiles p
      join auth.users u on u.id = p.id
     where (p.is_manager or p.is_admin)
       and p.suspended_at is null
       and u.email is not null
       and not exists (
         select 1
           from public.notification_opt_outs o
          where o.user_id = p.id
       )
     order by u.email
     limit 50;
end;
$$;

comment on function public.notification_recipients(text) is
  'Members only, and only with the server-held key. The addresses of every manager and admin who is not suspended and has not been switched off. P0069 notify_key_invalid for a wrong, empty or missing key; P0031 not_a_member.';

revoke all on function public.notification_recipients(text) from public;
revoke all on function public.notification_recipients(text) from anon;
grant execute on function public.notification_recipients(text) to authenticated;

-- ---------------------------------------------------------------------------
-- set_manager_notifications(p_email, p_enabled)
--
-- Admins only. Keyed by email, like set_manager() and set_admin(), for the same
-- reason: two people can share a display name. The target must already hold a
-- role; there is no switch for an ordinary member (P0070).
--
-- A null p_enabled means ON, the safe direction here (the siblings treat null as
-- off because for them off is the safe direction). Turning on deletes the row,
-- turning off inserts it, and both are idempotent.
--
-- An admin may switch themselves off; nothing stops that, and nothing needs to:
-- the fallback address covers the case where every switch is off.
-- ---------------------------------------------------------------------------
create or replace function public.set_manager_notifications(
  p_email text,
  p_enabled boolean
)
returns table (
  display_name text,
  notifications boolean
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_target uuid;
  v_on boolean := coalesce(p_enabled, true);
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

  if not exists (
    select 1
      from public.profiles p
     where p.id = v_target
       and (p.is_manager or p.is_admin)
  ) then
    raise exception 'not_on_team' using errcode = 'P0070';
  end if;

  if v_on then
    delete from public.notification_opt_outs o
     where o.user_id = v_target;
  else
    insert into public.notification_opt_outs (user_id, set_by)
    values (v_target, (select auth.uid()))
    on conflict (user_id) do nothing;
  end if;

  return query
    select p.display_name,
           not exists (
             select 1
               from public.notification_opt_outs o
              where o.user_id = p.id
           )
      from public.profiles p
     where p.id = v_target;
end;
$$;

comment on function public.set_manager_notifications(text, boolean) is
  'Admins only. Turns the application and report emails on or off for the manager or admin with this email. P0070 not_on_team if they hold no role, P0045 no_such_member, P0029 invalid_email, P0027 admin_only.';

revoke all on function public.set_manager_notifications(text, boolean) from public;
revoke all on function public.set_manager_notifications(text, boolean) from anon;
grant execute on function public.set_manager_notifications(text, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- list_managers(), with the switch.
--
-- The same roster as 0024, the same admin-only gate, the same email (the
-- address is what the two role functions and this one are keyed by), plus one
-- column. Dropped and created again because a result type cannot be changed in
-- place; the grants are repeated exactly.
-- ---------------------------------------------------------------------------
drop function if exists public.list_managers();

create function public.list_managers()
returns table (
  display_name text,
  email text,
  is_manager boolean,
  is_admin boolean,
  notifications boolean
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
    select p.display_name,
           u.email::text,
           p.is_manager,
           p.is_admin,
           not exists (
             select 1
               from public.notification_opt_outs o
              where o.user_id = p.id
           )
      from public.profiles p
      join auth.users u on u.id = p.id
     where p.is_manager or p.is_admin
     order by p.is_admin desc, p.display_name asc
     limit 200;
end;
$$;

comment on function public.list_managers() is
  'Admins only. Everybody holding a manager or admin role, admins first, with whether they receive the application and report emails. Returns the email because set_manager(), set_admin() and set_manager_notifications() are keyed by it; returns no ids.';

revoke all on function public.list_managers() from public;
revoke all on function public.list_managers() from anon;
grant execute on function public.list_managers() to authenticated;

commit;
