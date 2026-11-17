-- Deleting a campaign link that nobody has ever joined through.
--
-- WRITTEN 2026-11-16. NOT APPLIED. For review. The app does not call this yet:
-- the delete button and its action are written after this is approved
-- (docs/WORKFLOW.md), and a test for it (21) with them.
--
-- WHY. /admin/links lists every link, and a manager who makes a campaign link
-- with a typo, or one that is never used, has no way to remove it: the only
-- control is the switch, so the list fills up with dead links. referral_links has
-- no client grants and no delete policy, so a delete can only be a function.
--
-- THE RULE, as asked:
--   * only a CAMPAIGN link can be deleted. A member link and an artist link
--     belong to a person and are created by triggers when the person (or the
--     artist) is created; they can be switched off and never deleted.
--   * only when NOBODY HAS JOINED THROUGH IT: no profile has it as
--     referred_by_link.
--
-- THE CAVEAT TO READ. "Never had a join" is answered from the one place a join is
-- recorded, profiles.referred_by_link. There is no separate log of joins. A
-- member whose profile was later deleted (the app has no way to do that; the
-- SQL editor does) takes their join with them, so a link they alone used reads
-- as never joined and can be deleted. profiles.referred_by_link is also what
-- the counts on /admin/links are made from, so this agrees with the screen.
--
-- WHAT IT DOES NOT DO TO PEOPLE. Deleting a link with joiners is refused, so the
-- foreign key profiles.referred_by_link -> referral_links ON DELETE SET NULL
-- (0016), which would otherwise silently un-attribute those members, never
-- fires through this function.
--
-- WHAT A DELETED LINK LOOKS LIKE. referral_link_status() for its slug reports
-- 'invalid', not 'closed': a poster that carries it says the link is not valid.
-- The slug can be used again by a new link.
--
-- RACES. The link row is locked (FOR UPDATE) BEFORE the joins are counted. A join
-- in flight holds a KEY SHARE lock on the link through its foreign key, which
-- conflicts with FOR UPDATE, so this waits for it to finish and then counts it,
-- and refuses. A join that starts after the delete finds no link and fails with
-- the ordinary "link not found".
--
-- ERROR CODES. P0067 and P0068, continuing from P0066 (0031). Messages are
-- matched by name in src/lib/referrals/messages.ts, so the app needs a sentence
-- for each (written with the app side, after this is approved):
--   P0067 link_has_joins        somebody has already joined through it
--   P0068 link_not_deletable    it is a member or an artist link
-- and it reuses the existing manager_only (P0026), invalid_link (P0029) and
-- link_not_found (P0028).
--
-- Managers and admins (is_manager() is true for an admin, 0018), like the other
-- link writes. SECURITY DEFINER, search_path pinned, no grant to anon.

begin;

create or replace function public.delete_campaign_link(p_link_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_link public.referral_links%rowtype;
  v_joined integer;
begin
  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  if p_link_id is null then
    raise exception 'invalid_link' using errcode = 'P0029';
  end if;

  -- Locked before anything is counted, for the reason in the header.
  select l.*
    into v_link
    from public.referral_links l
   where l.id = p_link_id
     for update;

  if not found then
    raise exception 'link_not_found' using errcode = 'P0028';
  end if;

  if v_link.kind <> 'campaign' then
    raise exception 'link_not_deletable' using errcode = 'P0068';
  end if;

  select count(*)::integer
    into v_joined
    from public.profiles p
   where p.referred_by_link = v_link.id;

  if v_joined > 0 then
    raise exception 'link_has_joins' using errcode = 'P0067';
  end if;

  delete from public.referral_links l
   where l.id = v_link.id;
end;
$$;

comment on function public.delete_campaign_link(uuid) is
  'Managers and admins. Deletes a CAMPAIGN link that nobody has joined through (no profile has it as referred_by_link). Member and artist links are never deleted. P0068 link_not_deletable, P0067 link_has_joins, P0028 link_not_found, P0026 manager_only.';

revoke all on function public.delete_campaign_link(uuid) from public;
revoke all on function public.delete_campaign_link(uuid) from anon;
grant execute on function public.delete_campaign_link(uuid) to authenticated;

commit;
