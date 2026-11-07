-- M3c: the follower count shown on an artist page.
--
-- my_follower_count() (0012) answers "how many people follow me" and is keyed
-- on auth.uid(). An artist page needs the same number for somebody else, so it
-- takes an id. The two are kept separate rather than merged into one function
-- with a nullable argument: "me" and "them" have different callers and
-- different reasons, and merging them would make the auth.uid() case depend on
-- an argument being null.
--
-- A count and nothing else. artist_follows has no SELECT policy for other
-- people's rows — a member can read only their own follows — so without this
-- function the artist page could not show a number at all. It must not become a
-- way to read the list: the return type is integer, there is no set-returning
-- variant, and the query inside never leaves this function.

create or replace function public.artist_follower_count(p_artist_id uuid)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'not_signed_in' using errcode = 'P0001';
  end if;

  -- Members only, like every other read in the app. A session that has not
  -- finished onboarding gets nothing.
  if not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0002';
  end if;

  -- artist_follows_artist_idx (0011) covers this.
  return (
    select count(*)::integer
      from public.artist_follows f
     where f.artist_id = p_artist_id
  );
end;
$$;

comment on function public.artist_follower_count(uuid) is
  'Number of members following p_artist_id. A count only — never the identities. my_follower_count() (0012) remains the auth.uid()-scoped version.';

revoke all on function public.artist_follower_count(uuid) from public;
revoke all on function public.artist_follower_count(uuid) from anon;
grant execute on function public.artist_follower_count(uuid) to authenticated;
