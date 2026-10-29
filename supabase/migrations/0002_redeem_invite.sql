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
-- Atomic by construction:
--   * SELECT ... FOR UPDATE serialises concurrent redemptions of one code, so
--     of two racing callers exactly one sees used_by is null and the other
--     gets invite_already_used.
--   * The profile insert is ON CONFLICT DO NOTHING, so a double submit by the
--     same user is idempotent rather than a 23505.
--   * The invite is marked used and the profile created in the same
--     transaction: either both happen or neither does.
-- ---------------------------------------------------------------------------
create or replace function public.redeem_invite(p_code text)
returns public.profiles
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_invite public.invites%rowtype;
  v_profile public.profiles%rowtype;
  v_display_name text;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  -- Already onboarded: return the existing profile untouched.
  select * into v_profile from public.profiles where id = v_uid;
  if found then
    return v_profile;
  end if;

  -- Lock the invite for the rest of the transaction.
  select * into v_invite
  from public.invites
  where code = upper(btrim(coalesce(p_code, '')))
  for update;

  if not found then
    raise exception 'invite_not_found' using errcode = 'P0002';
  end if;

  if v_invite.used_by is not null then
    -- Same user retrying (double submit, two tabs, link opened twice).
    if v_invite.used_by = v_uid then
      select * into v_profile from public.profiles where id = v_uid;
      if found then
        return v_profile;
      end if;
    end if;

    raise exception 'invite_already_used' using errcode = 'P0003';
  end if;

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

  update public.invites
  set used_by = v_uid,
      used_at = now()
  where id = v_invite.id;

  insert into public.profiles (id, display_name, invited_by)
  values (v_uid, coalesce(v_display_name, 'New listener'), v_invite.created_by)
  on conflict (id) do nothing;

  select * into v_profile from public.profiles where id = v_uid;

  -- Three fresh codes for the new member.
  insert into public.invites (code, created_by)
  select public.generate_invite_code(), v_uid
  from generate_series(1, 3);

  return v_profile;
end;
$$;

revoke all on function public.redeem_invite(text) from public;
grant execute on function public.redeem_invite(text) to authenticated;
