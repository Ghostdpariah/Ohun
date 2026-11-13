-- Referral step 2, addendum: decide_application() hands back the applicant's
-- address, so the app can tell them what was decided.
--
-- ---------------------------------------------------------------------------
-- WHY THIS MIGRATION EXISTS AT ALL
--
-- Nothing in the app can reach another member's email. profiles has no email
-- column — it lives in auth.users — and no function in 0016 to 0024 returns
-- one except list_managers(), which is admin-only and covers people who
-- already hold a role. list_pending_applications() leaves it out on purpose.
--
-- So an approve/decline email cannot be sent without widening something. This
-- is the narrowest widening I could find: the address comes back from the call
-- that DECIDES, which can only be made once per application, only by a
-- manager, and only for an application that is still open.
--
-- What this does and does not promise:
--
--   * The Ohun UI never shows the address to the manager. The server action
--     receives it, hands it to the mail API and returns a state object that
--     does not contain it.
--   * That is a property of our screen, NOT of the database. The anon key is
--     public, so a manager who calls this RPC directly — curl, the browser
--     console — reads the address of every applicant they decide. If that is
--     not acceptable, the alternative is sending mail from inside Postgres and
--     never returning the address at all, which needs pg_net and an API key
--     stored in the database.
--
-- Nothing else widens. list_pending_applications() is untouched, so the QUEUE
-- still carries no addresses: a manager browsing applications they have not
-- decided learns nothing.
-- ---------------------------------------------------------------------------
--
-- No new error codes. Codes in use still run to P0045, and P0010 and P0037
-- stay free. Never P0004.
--
-- ---------------------------------------------------------------------------
-- THIS FILE IS WRAPPED IN begin/commit, and that is load-bearing.
--
-- `create or replace function` CANNOT change a return type (42P13), and adding
-- a column to a `returns table (...)` list is changing it. So the function has
-- to be dropped first — and between the drop and the create there is no
-- decide_application at all. A failure in that window would leave the app with
-- a manager screen whose only button raises 42883. The transaction makes that
-- window impossible.
--
-- If it errors anyway, type `rollback;` before anything else. See the 42P13
-- section of docs/STATUS.md.
-- ---------------------------------------------------------------------------

begin;

drop function if exists public.decide_application(uuid, boolean);

create or replace function public.decide_application(
  p_application_id uuid,
  p_approved boolean
)
returns table (
  status text,
  artist_name text,
  decided_at timestamptz,
  applicant_email text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_app public.artist_applications%rowtype;
  v_status text;
  v_decided timestamptz := now();
  v_constraint text;
  v_email text;
begin
  if not public.is_manager() then
    raise exception 'manager_only' using errcode = 'P0026';
  end if;

  select a.* into v_app
    from public.artist_applications a
   where a.id = p_application_id
     and a.status = 'pending'
     for update;

  if not found then
    raise exception 'application_not_open' using errcode = 'P0041';
  end if;

  if v_app.user_id = v_uid and not public.is_admin() then
    raise exception 'own_application' using errcode = 'P0043';
  end if;

  v_status := case when p_approved then 'approved' else 'declined' end;

  if p_approved then
    begin
      insert into public.artists (id, artist_name)
      values (v_app.user_id, v_app.artist_name);
    exception
      when unique_violation then
        get stacked diagnostics v_constraint = constraint_name;

        if v_constraint = 'artists_name_unique' then
          raise exception 'artist_name_taken' using errcode = 'P0042';
        elsif v_constraint = 'artists_pkey' then
          raise exception 'already_artist' using errcode = 'P0039';
        else
          raise;
        end if;
    end;
  end if;

  update public.artist_applications as a
     set status = v_status,
         decided_by = v_uid,
         decided_at = v_decided
   where a.id = v_app.id;

  -- Read AFTER the decision, so an address is only ever produced alongside a
  -- decision that actually happened. Null is possible in principle — the auth
  -- row could be gone while the profile cascade has not caught up — and the
  -- app treats that as "decided, not emailed" rather than as a failure.
  select u.email::text into v_email
    from auth.users u
   where u.id = v_app.user_id;

  return query select v_status, v_app.artist_name, v_decided, v_email;
end;
$$;

comment on function public.decide_application(uuid, boolean) is
  'Managers only, on an open application only. Approving inserts public.artists, which fires the 0016 trigger that creates the artist''s referral link. A manager cannot decide their own unless they are an admin. Returns the applicant''s email so the caller can tell them the outcome: this is the only place an applicant''s address is readable, it is produced once per application, and the queue still carries none.';

revoke all on function public.decide_application(uuid, boolean) from public;
revoke all on function public.decide_application(uuid, boolean) from anon;
grant execute on function public.decide_application(uuid, boolean) to authenticated;

commit;
