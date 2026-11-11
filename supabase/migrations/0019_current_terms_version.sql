-- Referral links, step 4: let a member read the terms version in force.
--
-- Why this exists at all. accept_terms() (0017) takes the version as an
-- argument and refuses any value that is not app_settings.terms_version. The
-- terms interstitial therefore has to know that string before it can send it —
-- and after 0016-0018 there was no way for it to find out:
--
--   * app_settings carries no grants for anon or authenticated, by design
--   * get_limits() (0018) is manager-only
--   * referral_link_status() (0017) does return terms_version, but it needs a
--     slug, and the interstitial has none: the person is already a member and
--     did not arrive through a link
--
-- There was one accidental path. referral_link_status() returns the version for
-- ANY argument, an invalid slug included, so a call with a junk string yields
-- it. That works, and it is exactly the kind of thing that reads as a bug to
-- the next person: a route guard asking about a link that does not exist in
-- order to read a global setting. This function makes the intent explicit.
--
-- The value is not sensitive. It is a label for text published at /terms, and
-- referral_link_status() already hands it to anonymous visitors on the join
-- page. The grant is still narrowed to authenticated, because nothing
-- anonymous needs it: the join page gets it from the status call it is already
-- making.
--
-- Error codes: P0034, continuing from P0033 (0018). P0010 is also free, and
-- deliberately stays that way — see docs/SECURITY.md. P0004 is never used.

-- ---------------------------------------------------------------------------
-- current_terms_version()
--
-- SECURITY DEFINER because app_settings is unreachable for every client role,
-- which is the whole point of the function.
--
-- STABLE, not IMMUTABLE: set_terms_version() (0018) can change the answer, so
-- it is fixed within a statement and no further.
--
-- It raises rather than returning null when the singleton is missing. Null
-- would be the worst available answer: the proxy compares the member's stored
-- terms_version against this, and a null would never match, so every member
-- would be held on the consent interstitial — and accept_terms() would refuse
-- every acceptance, because a null version matches nothing either. A raise is
-- something the caller can recognise and let through; a null is a silent lock
-- on the whole app.
-- ---------------------------------------------------------------------------
create or replace function public.current_terms_version()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_version text;
begin
  select s.terms_version into v_version
    from public.app_settings s
   where s.id;

  -- 0016 inserts the singleton in the same migration that creates the table,
  -- and the primary key makes a second row impossible, so this is a
  -- "the database is not what the code thinks it is" condition rather than a
  -- state the application can reach.
  if v_version is null then
    raise exception 'settings_missing' using errcode = 'P0034';
  end if;

  return v_version;
end;
$$;

comment on function public.current_terms_version() is
  'The terms version in force, for the consent interstitial and the route guard. Raises settings_missing (P0034) rather than returning null, which would lock every member out.';

revoke all on function public.current_terms_version() from public;
revoke all on function public.current_terms_version() from anon;
grant execute on function public.current_terms_version() to authenticated;
