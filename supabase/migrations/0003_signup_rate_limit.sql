-- M1: rate limiting for invite-code attempts.
--
-- The database never sees an IP or an email. The server computes
--
--   hmac_sha256(RATE_LIMIT_PEPPER, normalised_ip_or_email)
--
-- and passes only that hex digest here. Because the pepper lives in the
-- server environment and not in the database, a dump of this table cannot be
-- reversed by hashing candidate addresses — the attacker would also need the
-- pepper. This is pseudonymisation: the digest is stable enough to count per
-- person, but is not personal data on its own.
--
-- The table is not readable or writable from the browser: RLS is on with no
-- policies, and anon/authenticated have every privilege revoked.

create table if not exists public.signup_attempts (
  bucket text not null check (bucket in ('ip', 'email')),
  -- hmac-sha256 hex digest, computed server-side. 64 hex characters.
  key_hash text not null,
  window_start timestamptz not null,
  attempts integer not null default 0,
  primary key (bucket, key_hash, window_start)
);

create index if not exists signup_attempts_window_idx
  on public.signup_attempts (window_start);

alter table public.signup_attempts enable row level security;
-- No policies on purpose.

revoke all on table public.signup_attempts from anon, authenticated;

-- ---------------------------------------------------------------------------
-- The only entry point. Increments a counter and reports whether the caller is
-- still under the limit. Fixed windows (not sliding) keep this to one atomic
-- upsert.
--
-- `anon` must be able to execute it: the signup form runs before a session
-- exists. A browser calling it directly can only exhaust its own bucket — it
-- cannot read, reset or enumerate counters.
-- ---------------------------------------------------------------------------
create or replace function public.check_rate_limit(
  p_bucket text,
  p_key_hash text,
  p_limit integer,
  p_window_seconds integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_window_start timestamptz;
  v_attempts integer;
begin
  if p_bucket not in ('ip', 'email') then
    raise exception 'invalid bucket' using errcode = '22023';
  end if;

  -- Only a hex HMAC digest is accepted. This is the contract that keeps raw
  -- addresses out of the table even if a caller is careless.
  if p_key_hash is null or p_key_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'expected a hex hmac-sha256 digest' using errcode = '22023';
  end if;

  if p_window_seconds is null or p_window_seconds < 1 then
    raise exception 'invalid window' using errcode = '22023';
  end if;

  v_window_start := to_timestamp(
    floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds
  );

  insert into public.signup_attempts (bucket, key_hash, window_start, attempts)
  values (p_bucket, p_key_hash, v_window_start, 1)
  on conflict (bucket, key_hash, window_start)
  do update set attempts = public.signup_attempts.attempts + 1
  returning attempts into v_attempts;

  -- Cleanup bounded to this key: it walks the primary-key prefix, never the
  -- whole table, so it costs nothing on a hot path.
  delete from public.signup_attempts
  where bucket = p_bucket
    and key_hash = p_key_hash
    and window_start < now() - interval '1 day';

  return v_attempts <= p_limit;
end;
$$;

revoke all on function public.check_rate_limit(text, text, integer, integer)
  from public;
grant execute on function public.check_rate_limit(text, text, integer, integer)
  to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Sweeps every bucket. Not callable from the app: revoked from PUBLIC and from
-- both app roles, so it only runs from the SQL editor or a scheduled job.
--
--   select public.cleanup_rate_limit_rows();
--
-- On Supabase you can also schedule it with pg_cron, e.g. nightly at 03:00:
--   select cron.schedule('cleanup-rate-limit', '0 3 * * *',
--                        $$select public.cleanup_rate_limit_rows()$$);
-- ---------------------------------------------------------------------------
create or replace function public.cleanup_rate_limit_rows(
  p_older_than interval default '1 day'
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_deleted integer;
begin
  delete from public.signup_attempts
  where window_start < now() - p_older_than;

  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$$;

revoke all on function public.cleanup_rate_limit_rows(interval) from public;
revoke all on function public.cleanup_rate_limit_rows(interval) from anon, authenticated;
