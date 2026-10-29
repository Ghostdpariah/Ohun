-- M1: invite validation and atomic redemption.
--
-- Both functions are SECURITY DEFINER so the client never needs a
-- service_role key and never touches the invites table directly. They are the
-- only supported way to read a code's state or consume one.

-- ---------------------------------------------------------------------------
-- Pre-flight check used by the signup server action, before the magic link is
-- sent. Returns a boolean only: it never reveals who owns a code or when it
-- was used. Callers rate-limit this; it is otherwise an enumeration oracle.
-- ---------------------------------------------------------------------------
create or replace function public.invite_is_redeemable(p_code text)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1
    from public.invites
    where code = upper(btrim(coalesce(p_code, '')))
      and used_by is null
  );
$$;

revoke all on function public.invite_is_redeemable(text) from public;
grant execute on function public.invite_is_redeemable(text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Redeem an invite for the signed-in user.
--
-- The claim is ONE statement:
--
--   update invites set used_by = ..., used_at = now()
--    where code = ... and used_by is null
--   returning ...
--
-- There is no read-then-write window. Concurrency is resolved by Postgres row
-- locking: a second caller blocks on the row, then re-evaluates
-- `used_by is null` against the committed version, matches nothing, and gets
-- zero rows. Exactly one caller can ever claim a given code.
--
-- The rest of the function runs only for the caller that won the claim.
-- ---------------------------------------------------------------------------
create or replace function public.redeem_invite(p_code text)
returns public.profiles
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_code text := upper(btrim(coalesce(p_code, '')));
  v_invite public.invites%rowtype;
  v_profile public.profiles%rowtype;
  v_display_name text;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  -- Already onboarded: return the existing profile without burning a code.
  select * into v_profile from public.profiles where id = v_uid;
  if found then
    return v_profile;
  end if;

  -- ---- the claim -----------------------------------------------------------
  update public.invites
     set used_by = v_uid,
         used_at = now()
   where code = v_code
     and used_by is null
  returning * into v_invite;

  if not found then
    -- The claim failed. Only now, for the error message, look at why.
    select * into v_invite from public.invites where code = v_code;

    if not found then
      raise exception 'invite_not_found' using errcode = 'P0002';
    end if;

    -- Same person retrying (double submit, two tabs, link opened twice).
    if v_invite.used_by = v_uid then
      select * into v_profile from public.profiles where id = v_uid;
      if found then
        return v_profile;
      end if;
    end if;

    raise exception 'invite_already_used' using errcode = 'P0003';
  end if;

  -- ---- we own the code from here ------------------------------------------
  -- Display name: a readable form of the email local part, digits stripped,
  -- separators turned into spaces ("kemi.o2" -> "Kemi O"). Falls back to a
  -- neutral label. The email itself is never stored or exposed.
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

  insert into public.profiles (id, display_name, invited_by)
  values (v_uid, coalesce(v_display_name, 'New listener'), v_invite.created_by)
  on conflict (id) do nothing
  returning * into v_profile;

  if v_profile.id is null then
    -- The same person redeemed two different codes at once and the other call
    -- created the profile first. Hand this code back rather than burning it.
    update public.invites
       set used_by = null,
           used_at = null
     where id = v_invite.id
       and used_by = v_uid;

    select * into v_profile from public.profiles where id = v_uid;
    return v_profile;
  end if;

  -- Three fresh member codes (is_bootstrap stays false).
  insert into public.invites (code, created_by)
  select public.generate_invite_code(), v_uid
  from generate_series(1, 3);

  return v_profile;
end;
$$;

revoke all on function public.redeem_invite(text) from public;
grant execute on function public.redeem_invite(text) to authenticated;
