-- Cleanup and a scheduled job: the last loose ends from the staleness audits.
--
-- WRITTEN 2026-11-15. NOT APPLIED. Test 19 and the trimmed test 07 are for
-- AFTER it is applied. Three unrelated things share this file because each is
-- small, each was on STATUS's cleanup list, and each wants to be reviewed once.
--
-- ORDER OF WORK, and it matters. Part 3 DROPS two columns of profiles that the
-- app used to select. The commit that stopped selecting them (321238c, "Cleanup:
-- remove the legacy single-photo code") has to be DEPLOYED before this file is
-- applied, or the running app asks for a column that is gone and every page that
-- reads a profile fails. Apply this to development first, with the new code
-- running, and only then to production.
--
-- ---------------------------------------------------------------------------
-- 1. THE RATE-LIMIT CLEAN-UP RUNS ITSELF
--
-- cleanup_rate_limit_rows() (0003) has existed since the sign-in limit did, and
-- nothing has ever called it: STATUS lists "schedule cleanup_rate_limit_rows"
-- under the pre-beta work and the privacy draft promises the digests go "after
-- about a day". This schedules it with pg_cron, nightly at 03:00 UTC (04:00 in
-- Ile-Ife), under the name the 0003 comment already suggested.
--
-- pg_cron on Supabase: it is an extension (Database, Extensions) and Supabase
-- Cron is built on it. Supabase's own pages do not state which plans have it;
-- third-party guides say every plan does, free included. [Likely, not confirmed
-- on Supabase's pricing page.] The production project is on Pro either way. If
-- the extension is not available on a project, `create extension` fails and the
-- WHOLE file rolls back with it, loudly: a quiet skip would leave the privacy
-- draft promising a deletion that never happens.
--
-- A project on the free plan pauses when idle and a paused project runs no
-- jobs, so on development the clean-up simply waits for the next wake-up.
--
-- Re-running is safe: cron.schedule() with an existing job name updates that job.
-- To remove it:  select cron.unschedule('cleanup-rate-limit');
--
-- ---------------------------------------------------------------------------
-- 2. A SUSPENDED MEMBER'S INVITE CODES STOP WORKING
--
-- 0030 made a referral LINK read as closed while its owner is suspended, and
-- recorded that redeem_invite() and the old invite codes were not covered. They
-- are now. invite_is_redeemable() and redeem_invite() are replaced from 0002
-- with one condition added to each: the code's creator, when it has one, is not
-- suspended. A code nobody created (a bootstrap code) is unaffected, a member
-- who has already redeemed a code is unaffected, and lifting the suspension
-- makes the code work again.
--
-- No new error code, and nothing that tells a refused code from a spent one: the
-- pre-check says false, exactly as for a used or unknown code, and redeem_invite
-- raises invite_already_used (P0003), the same as for a spent code. The refusal
-- is in the claim, so the code is never touched and the transaction gives nothing
-- back because nothing was taken.
--
-- Both keep their signatures and return types (redeem_invite still returns
-- public.profiles), so there is no 42P13 risk.
--
-- ---------------------------------------------------------------------------
-- 3. THE LEGACY SINGLE-PHOTO MODEL IS DROPPED
--
-- 0022 replaced profiles.photo_path with six slots in profile_photos and left the
-- old model in place for a cleanup landing. This is it:
--
--   public.set_my_photo(text)       0013, wrote photo_path. No screen calls it.
--   public.clear_my_photo()         0013, nulled photo_path. No screen calls it.
--   profiles.photo_path             0013, read by nothing since 0022
--   profiles.photo_visibility       0006, read and written by nothing since 0022
--
-- Dropping a column drops what hangs off it: profiles_photo_path_shape and
-- profiles_photo_visibility (the CHECKs) and photo_visibility's UPDATE grant,
-- which is a column privilege and goes with the column. The 0023 backfill that
-- copied them into profile_photos has long since run. No live function or policy
-- reads either column; the audit of every later definition found only comments.
--
-- NOT touched, and still there: profiles.photo_url (0001, legacy, never granted
-- since 0006), and can_view_avatar() (0013), which nothing live calls since 0022
-- but which test 07 still exercises. Dropping those is a decision for another
-- day, not part of this list.
--
-- The app side was done first: the two server actions, ProfileRow's two fields,
-- the PhotoVisibility type and the two schema-contract entries are gone.
--
-- Wrapped in begin/commit, like 0028 to 0031, so a failure part-way leaves none of
-- it applied. If it errors mid-run, `rollback;` before anything else.

begin;

-- ===========================================================================
-- 1. pg_cron
-- ===========================================================================
create extension if not exists pg_cron with schema pg_catalog;

grant usage on schema cron to postgres;

do $$
begin
  perform cron.schedule(
    'cleanup-rate-limit',
    '0 3 * * *',
    $job$select public.cleanup_rate_limit_rows()$job$
  );
end;
$$;

-- ===========================================================================
-- 2. A suspended creator's invite codes
-- ===========================================================================
create or replace function public.invite_is_redeemable(p_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.invites i
    where i.code = upper(btrim(coalesce(p_code, '')))
      and i.used_at is null
      -- 0032: a code whose creator is suspended is not redeemable, and reads
      -- exactly like a spent or unknown one.
      and not exists (
        select 1
        from public.profiles op
        where op.id = i.created_by
          and op.suspended_at is not null
      )
  );
$$;

comment on function public.invite_is_redeemable(text) is
  'Whether a code can be redeemed: it exists, is unspent, and its creator, if it has one, is not suspended (0032). Returns a boolean and nothing else, so an unknown, a used and a refused code are indistinguishable.';

revoke all on function public.invite_is_redeemable(text) from public;
grant execute on function public.invite_is_redeemable(text) to anon, authenticated;

create or replace function public.redeem_invite(p_code text)
returns public.profiles
language plpgsql
security definer
set search_path = ''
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

  -- Already a member: refuse, and let the caller's transaction roll back.
  select * into v_profile from public.profiles where id = v_uid;
  if found then
    raise exception 'already_member' using errcode = 'P0004';
  end if;

  -- ---- the claim -----------------------------------------------------------
  --
  -- 0032: not while the code's CREATOR is suspended. The condition is part of the
  -- claim, so a refused code is never touched and the failure below reads it as
  -- "already used" (P0003), which is also what the pre-check answers. A code with
  -- no creator (a bootstrap code) is unaffected.
  update public.invites i
     set used_by = v_uid,
         used_at = now()
   where i.code = v_code
     and i.used_at is null
     and not exists (
       select 1
       from public.profiles op
       where op.id = i.created_by
         and op.suspended_at is not null
     )
  returning * into v_invite;

  if not found then
    -- The claim failed. Only now, for the error message, look at why. The
    -- caller has no profile (checked above), so this is someone else's code.
    if exists (select 1 from public.invites where code = v_code) then
      raise exception 'invite_already_used' using errcode = 'P0003';
    end if;

    raise exception 'invite_not_found' using errcode = 'P0002';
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
  values (
    v_uid,
    left(coalesce(v_display_name, 'New listener'), 40),
    v_invite.created_by
  )
  on conflict (id) do nothing
  returning * into v_profile;

  if v_profile.id is null then
    -- Another call for this same user created the profile first. Raise rather
    -- than release the claim by hand: the transaction rollback gives the code
    -- back and keeps the function single-minded.
    raise exception 'already_member' using errcode = 'P0004';
  end if;

  -- Three fresh member codes (is_bootstrap stays false).
  insert into public.invites (code, created_by)
  select public.generate_invite_code(), v_uid
  from generate_series(1, 3);

  return v_profile;
end;
$$;

comment on function public.redeem_invite(text) is
  'Redeems an invite for the signed-in caller in one atomic claim. A code whose creator is suspended is refused as already used (0032). Returns the new profile row; already_member is P0004.';

revoke all on function public.redeem_invite(text) from public;
revoke all on function public.redeem_invite(text) from anon;
grant execute on function public.redeem_invite(text) to authenticated;

-- ===========================================================================
-- 3. The legacy single-photo model
-- ===========================================================================
drop function if exists public.set_my_photo(text);
drop function if exists public.clear_my_photo();

alter table public.profiles drop column if exists photo_path;
alter table public.profiles drop column if exists photo_visibility;

commit;
