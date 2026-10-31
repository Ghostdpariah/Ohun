-- Make invites.used_by checkable at commit rather than at statement time.
--
-- redeem_invite() claims the code by setting used_by = auth.uid() *before* it
-- inserts the profiles row that used_by points at. With an immediate foreign
-- key that statement fails, because the profile does not exist yet.
--
-- The claim itself must stay a single UPDATE (that is what makes it race-safe),
-- so the constraint moves instead of the function: DEFERRABLE INITIALLY
-- DEFERRED checks at COMMIT, by which point the profile row exists in the same
-- transaction. A failed redemption still rolls everything back together.
--
-- Constraint name is Postgres's default for the FK on invites.used_by.

alter table public.invites
  alter constraint invites_used_by_fkey deferrable initially deferred;
