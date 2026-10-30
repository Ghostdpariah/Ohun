-- Stop new objects in public from inheriting blanket grants.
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
-- On functions, note that Postgres grants EXECUTE to PUBLIC by default, so
-- revoking it from anon/authenticated here only closes those two routes. Every
-- function in this project therefore still carries its own
-- `revoke all … from public` plus targeted grants, which is the binding
-- control; these revokes keep future functions from inheriting anything by
-- accident.

alter default privileges in schema public
  revoke all on tables from anon;

alter default privileges in schema public
  revoke all on tables from authenticated;

alter default privileges in schema public
  revoke all on sequences from anon;

alter default privileges in schema public
  revoke all on sequences from authenticated;

alter default privileges in schema public
  revoke execute on functions from anon;

alter default privileges in schema public
  revoke execute on functions from authenticated;
