-- Referral links, step 2: the public check, the join itself, and consent for
-- the members who were already here.
--
-- Three functions:
--
--   referral_link_status()  answers "can this link be used, and what may I show
--                           about it?" to an anonymous visitor, before any
--                           session exists.
--   redeem_referral()       creates the profile after the magic link has been
--                           followed. It needs auth.uid(), so it can only run
--                           once the person is signed in.
--   accept_terms()          records consent for an EXISTING member. Every
--                           profile created before 0016 has null consent
--                           columns, and there is no second signup to hang
--                           them off, so the app shows an interstitial that
--                           calls this.
--
-- None of them is a rewrite of redeem_invite(). That function and public.invites
-- are untouched: an admin-made code still works exactly as it did, and it is
-- the fallback when no link is available. Note that a code bypasses the member
-- and daily caps entirely — see the README.
--
-- Error codes start at P0017 and never use P0004. P0004 is ASSERT_FAILURE,
-- `exception when others` does not catch it, and a test harness that expects a
-- refusal would abort instead of recording it. (0009 raises P0004 in seven
-- places; those are applied and tested, and are not a pattern to copy.)

-- ---------------------------------------------------------------------------
-- lagos_day_start()
--
-- The instant the current Africa/Lagos day began, as a timestamptz.
--
-- The daily cap has to be counted against a half-open range on created_at —
-- `>= lagos_day_start() and < lagos_day_start() + interval '1 day'` — and not
-- as `(created_at at time zone 'Africa/Lagos')::date = ...`. The two are
-- equivalent in result, but the cast wraps the indexed column in an
-- expression, which costs a sequential scan over profiles and makes
-- profiles_created_at_idx (0016) dead weight.
--
-- Counting in UTC instead would roll the day over at 01:00 local time, which
-- is the middle of the night the cap is meant to cover.
-- ---------------------------------------------------------------------------
create or replace function public.lagos_day_start()
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select date_trunc('day', now() at time zone 'Africa/Lagos')
           at time zone 'Africa/Lagos';
$$;

comment on function public.lagos_day_start() is
  'Start of the current Africa/Lagos day as a timestamptz, so the daily cap can be a sargable range on profiles.created_at.';

revoke all on function public.lagos_day_start() from public;
revoke all on function public.lagos_day_start() from anon, authenticated;

-- ---------------------------------------------------------------------------
-- referral_link_status()
--
-- Executable by anon: the join page has to answer before anybody signs in.
--
-- What it returns, and what it deliberately does not:
--
--   * status         open | full | closed | invalid
--   * kind           member | artist | campaign, so the page can say "artist"
--   * label          the name, but only for an OPEN artist or campaign link. A
--                    member link always reads "a member" — the whole point of
--                    a member link is that it does not disclose whose it is.
--   * terms_version  the version the consent boxes are recording against. The
--                    page has to send it back to redeem_referral(), which
--                    accepts no other value, so an anonymous visitor needs it
--                    before signing in. It is a label for text published at
--                    /terms, so there is nothing in it to protect.
--
-- "full" folds three separate ceilings together on purpose: the link's own
-- max_joins, the campus max_members, and the campus-wide max_joins_per_day.
-- The visitor does not need to know which one is binding, and telling them
-- would leak the campus's headcount.
--
-- This function distinguishes 'invalid' from 'closed', so it does confirm
-- whether a slug exists. That is the join status contract and it is deliberate
-- — a visitor with a mistyped link has to be told something different from a
-- visitor with a switched-off one. It does mean slugs are enumerable, which is
-- why the app rate-limits repeated misses per IP: member slugs are 8 random
-- characters out of 1.1e12, but artist and campaign slugs are meant to be
-- readable and are therefore guessable by design.
-- ---------------------------------------------------------------------------
create or replace function public.referral_link_status(p_slug text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_link public.referral_links%rowtype;
  v_settings public.app_settings%rowtype;
  v_day_start timestamptz;
  v_joins integer;
  v_members integer;
  v_today integer;
  v_status text;
  v_label text;
begin
  select * into v_settings from public.app_settings s where s.id;

  select * into v_link
    from public.referral_links l
   where l.slug = lower(btrim(coalesce(p_slug, '')));

  if not found then
    return jsonb_build_object(
      'status', 'invalid',
      'label', null,
      'kind', null,
      'terms_version', v_settings.terms_version
    );
  end if;

  if not v_link.active or not coalesce(v_settings.signups_open, true) then
    v_status := 'closed';
  else
    select count(*)::integer into v_joins
      from public.profiles p
     where p.referred_by_link = v_link.id;

    select count(*)::integer into v_members from public.profiles;

    v_day_start := public.lagos_day_start();

    select count(*)::integer into v_today
      from public.profiles p
     where p.created_at >= v_day_start
       and p.created_at < v_day_start + interval '1 day';

    if v_joins >= v_link.max_joins
       or v_members >= v_settings.max_members
       or v_today >= v_settings.max_joins_per_day then
      v_status := 'full';
    else
      v_status := 'open';
    end if;
  end if;

  -- A closed or full link shows no name at all: there is nothing to do on the
  -- page except sign in, and the label would be the only thing leaked.
  if v_status = 'open' then
    v_label := case
                 when v_link.kind = 'member' then 'a member'
                 else v_link.label
               end;
  end if;

  return jsonb_build_object(
    'status', v_status,
    'label', v_label,
    'kind', v_link.kind,
    'terms_version', v_settings.terms_version
  );
end;
$$;

comment on function public.referral_link_status(text) is
  'Open/full/closed/invalid for a slug, plus a label that is never a member''s name and the terms version to record consent against. Anon may call it: the join page runs before sign-in.';

revoke all on function public.referral_link_status(text) from public;
grant execute on function public.referral_link_status(text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- redeem_referral()
--
-- Creates the caller's profile through a link. Same shape as redeem_invite():
-- SECURITY DEFINER, pinned search_path, reads the email from auth.users and
-- derives a display name from it without ever storing or returning the address.
--
-- The terms version is checked against app_settings, not merely recorded.
-- Everything this function receives is client-controlled — the app routes the
-- slug and the consent flags through auth user_metadata, which anyone holding
-- the public anon key can write — so a version string that is merely stored
-- would be a consent record nobody could stand behind. Matching it against the
-- single version in force means the stored row says "this person accepted the
-- text that was in force", and a stale page is told to reload rather than
-- silently recording consent to text it never showed.
--
-- The caps are checked under ONE advisory lock, taken after the cheap checks
-- and before the first count. Without it, two callers arriving together both
-- read "149 today" and both insert, and the campus ends the day at 151. The
-- lock is transaction-scoped, so it is released on commit or on the exception
-- that aborts the join.
--
-- It issues no invite codes. A link is not a code: the code path exists so an
-- admin can hand out access without publishing a slug, and mixing the two would
-- mean every link join silently minted three more codes.
-- ---------------------------------------------------------------------------
create or replace function public.redeem_referral(
  p_slug text,
  p_age_confirmed boolean,
  p_terms_accepted boolean,
  p_terms_version text
)
-- It returns the acceptance timestamp, not the profile row. An earlier draft
-- returned `public.profiles`, which at the moment of a join is harmless —
-- photo_path, is_admin and is_manager are all still null or false — but which
-- would start leaking the day somebody adds a column. The app ignores the
-- value either way: success is the absence of an exception.
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_link public.referral_links%rowtype;
  v_settings public.app_settings%rowtype;
  v_accepted timestamptz;
  v_display_name text;
  v_day_start timestamptz;
  v_joins integer;
  v_members integer;
  v_today integer;
  v_referred_by uuid;
  v_terms text := left(btrim(coalesce(p_terms_version, '')), 40);
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  -- Both boxes are required, and `is not true` also rejects null.
  if p_age_confirmed is not true or p_terms_accepted is not true then
    raise exception 'consent_required' using errcode = 'P0023';
  end if;

  select * into v_settings from public.app_settings s where s.id;

  -- A blank version fails this too: app_settings.terms_version is constrained
  -- non-blank, so '' can never match it.
  if v_terms <> v_settings.terms_version then
    raise exception 'terms_version_mismatch' using errcode = 'P0030';
  end if;

  -- Already a member: refuse before touching anything else. Mirrors
  -- redeem_invite()'s already_member, with a new code because P0004 is
  -- ASSERT_FAILURE.
  if exists (select 1 from public.profiles p where p.id = v_uid) then
    raise exception 'already_member' using errcode = 'P0024';
  end if;

  select * into v_link
    from public.referral_links l
   where l.slug = lower(btrim(coalesce(p_slug, '')));

  if not found then
    raise exception 'referral_invalid' using errcode = 'P0017';
  end if;

  if not v_link.active then
    raise exception 'referral_inactive' using errcode = 'P0018';
  end if;

  if not coalesce(v_settings.signups_open, true) then
    raise exception 'signups_closed' using errcode = 'P0020';
  end if;

  -- ---- the caps, under one lock -------------------------------------------
  perform pg_advisory_xact_lock(hashtext('ohun:referral:join')::bigint);

  select count(*)::integer into v_joins
    from public.profiles p
   where p.referred_by_link = v_link.id;
  if v_joins >= v_link.max_joins then
    raise exception 'referral_full' using errcode = 'P0019';
  end if;

  select count(*)::integer into v_members from public.profiles;
  if v_members >= v_settings.max_members then
    raise exception 'campus_full' using errcode = 'P0021';
  end if;

  v_day_start := public.lagos_day_start();

  select count(*)::integer into v_today
    from public.profiles p
   where p.created_at >= v_day_start
     and p.created_at < v_day_start + interval '1 day';
  if v_today >= v_settings.max_joins_per_day then
    raise exception 'daily_join_limit' using errcode = 'P0022';
  end if;

  -- ---- the profile --------------------------------------------------------
  -- Same derivation as redeem_invite(): "kemi.o2" -> "Kemi O". The address is
  -- read here and nowhere else, and is neither stored nor returned.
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

  -- A self-referral is stored as null rather than as the link. The owner cannot
  -- normally be the joiner — owning a link needs a profile, and a profile is
  -- what this function creates — but a row that says "I referred myself" would
  -- inflate the owner's count, so it is dropped rather than trusted.
  v_referred_by := case when v_link.owner_id = v_uid then null else v_link.id end;

  insert into public.profiles (
    id, display_name, referred_by_link,
    age_confirmed_at, terms_accepted_at, terms_version
  )
  values (
    v_uid,
    left(coalesce(v_display_name, 'New listener'), 40),
    v_referred_by,
    now(), now(), v_terms
  )
  on conflict (id) do nothing
  returning terms_accepted_at into v_accepted;

  if v_accepted is null then
    -- Another call for this same user won the race. Raise rather than fall
    -- through: the caller is a member already, and the transaction rolls back.
    raise exception 'already_member' using errcode = 'P0024';
  end if;

  return v_accepted;
end;
$$;

comment on function public.redeem_referral(text, boolean, boolean, text) is
  'Creates the caller''s profile through a referral link and returns the acceptance time, never the profile row. Records consent against the version in force and refuses any other; issues no invite codes. Caps are checked under one advisory lock.';

revoke all on function public.redeem_referral(text, boolean, boolean, text) from public;
revoke all on function public.redeem_referral(text, boolean, boolean, text) from anon;
grant execute on function public.redeem_referral(text, boolean, boolean, text) to authenticated;

-- ---------------------------------------------------------------------------
-- accept_terms()
--
-- Consent for a member who already exists. 0016 adds the three consent columns
-- as nullable because there is no honest value to backfill them with: nobody
-- asked these people anything. The app shows them a one-time interstitial that
-- calls this, and the proxy keeps them there until it succeeds.
--
-- Idempotent: accepting again is allowed and simply rewrites the timestamps.
-- The alternative — refusing a second acceptance — would turn a double-tap or
-- a re-mounted form into an error page for no gain.
--
-- It refuses a caller with no profile rather than creating one. Joining is
-- redeem_referral()'s or redeem_invite()'s job, and both record consent
-- themselves; an accept_terms() that could mint a profile would be a third way
-- in, with no link and no cap check.
-- ---------------------------------------------------------------------------
create or replace function public.accept_terms(
  p_terms_version text,
  p_age_confirmed boolean
)
-- Returns the acceptance timestamp for the same reason redeem_referral() does,
-- and here it matters more: this one runs against an EXISTING member, whose
-- photo_path, is_admin and is_manager are real values, and photo_path must
-- never reach a client (docs/SECURITY.md).
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_settings public.app_settings%rowtype;
  v_accepted timestamptz;
  v_terms text := left(btrim(coalesce(p_terms_version, '')), 40);
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  if p_age_confirmed is not true then
    raise exception 'consent_required' using errcode = 'P0023';
  end if;

  select * into v_settings from public.app_settings s where s.id;

  if v_terms <> v_settings.terms_version then
    raise exception 'terms_version_mismatch' using errcode = 'P0030';
  end if;

  update public.profiles as p
     set age_confirmed_at  = now(),
         terms_accepted_at = now(),
         terms_version     = v_terms
   where p.id = v_uid
  returning p.terms_accepted_at into v_accepted;

  -- terms_accepted_at was just set to now(), so a null here can only mean the
  -- UPDATE matched no row.
  if v_accepted is null then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  return v_accepted;
end;
$$;

comment on function public.accept_terms(text, boolean) is
  'Records consent for an existing member, against the version in force only, and returns the acceptance time rather than the profile row. Idempotent. Never creates a profile.';

revoke all on function public.accept_terms(text, boolean) from public;
revoke all on function public.accept_terms(text, boolean) from anon;
grant execute on function public.accept_terms(text, boolean) to authenticated;
