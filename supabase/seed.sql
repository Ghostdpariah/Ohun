-- M1 seed: five bootstrap invite codes.
--
-- The first admin cannot exist before the first code, so these are created
-- unowned (created_by = null) and reassigned once an admin account exists:
--
--   update public.invites
--   set created_by = (select id from public.profiles where is_admin limit 1)
--   where created_by is null;
--
-- Codes are generated here, never hardcoded in application code, so rotating
-- them is a database operation rather than a deploy.

do $$
begin
  if (
    select count(*)
    from public.invites
    where created_by is null
      and used_by is null
  ) = 0 then
    insert into public.invites (code, created_by)
    select public.generate_invite_code(), null
    from generate_series(1, 5);
  else
    raise notice 'bootstrap invites already exist, skipping';
  end if;
end;
$$;

-- Print the codes so they can be handed out.
select code, created_at
from public.invites
where created_by is null
  and used_by is null
order by created_at;
