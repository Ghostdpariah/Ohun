-- Stop new tables in public from inheriting blanket grants.
--
-- Supabase configures default privileges so that anything created in public is
-- automatically granted to anon and authenticated. That is why 0001 has to
-- revoke after the fact before granting back precisely. This migration makes
-- the default safe instead: objects created from now on start with no
-- privileges for either app role and must be granted deliberately.
--
-- Scope note: ALTER DEFAULT PRIVILEGES is not retroactive. Existing tables are
-- already handled explicitly in 0001.
--
-- It applies to objects created by the role that runs it. Migrations run as
-- postgres, which is also the role Supabase's defaults were set by.
--
-- Functions are deliberately not included: EXECUTE is granted to PUBLIC by
-- Postgres itself, so revoking it from anon/authenticated alone would be
-- cosmetic. Every function in this project instead carries an explicit
-- `revoke all … from public` plus targeted grants, which is the stronger and
-- more legible form.

alter default privileges in schema public
  revoke all on tables from anon;

alter default privileges in schema public
  revoke all on tables from authenticated;

alter default privileges in schema public
  revoke all on sequences from anon;

alter default privileges in schema public
  revoke all on sequences from authenticated;
