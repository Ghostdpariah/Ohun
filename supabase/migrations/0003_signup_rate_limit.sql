-- M1: rate limiting for invite-code attempts.
--
-- Counters live in Postgres rather than process memory because the app runs on
-- serverless instances: an in-memory map resets on deploy and is not shared
-- between instances, so it would not actually stop guessing.
--
-- The raw IP and email are never stored, only a SHA-256 hash, so this table
-- cannot be turned into a list of addresses.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.signup_attempts (
  bucket text not null check (bucket in ('ip', 'email')),
  key_hash text not null,
  window_start timestamptz not null,
  attempts integer not null default 0,
  primary key (bucket, key_hash, window_start)
);

create index if not exists signup_attempts_window_idx
  on public.signup_attempts (window_start);

alter table public.signup_attempts enable row level security;
-- No policies on purpose: only the SECURITY DEFINER function below reads or
-- writes this table, so no client can inspect or reset its own counter.

-- ---------------------------------------------------------------------------
-- Increment a counter and report whether the caller is still under the limit.
-- Fixed windows (not sliding) keep this to a single atomic upsert.
-- ---------------------------------------------------------------------------
create or replace function public.register_signup_attempt(
  p_bucket text,
  p_key text,
  p_limit integer,
  p_window_seconds integer
)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_window_start timestamptz;
  v_attempts integer;
begin
  if p_bucket not in ('ip', 'email') then
    raise exception 'invalid bucket' using errcode = '22023';
  end if;

  if p_key is null or btrim(p_key) = '' then
    raise exception 'missing rate-limit key' using errcode = '22023';
  end if;

  if p_window_seconds is null or p_window_seconds < 1 then
    raise exception 'invalid window' using errcode = '22023';
  end if;

  v_window_start := to_timestamp(
    floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds
  );

  insert into public.signup_attempts (bucket, key_hash, window_start, attempts)
  values (
    p_bucket,
    encode(digest(btrim(lower(p_key)), 'sha256'), 'hex'),
    v_window_start,
    1
  )
  on conflict (bucket, key_hash, window_start)
  do update set attempts = public.signup_attempts.attempts + 1
  returning attempts into v_attempts;

  -- Opportunistic pruning, cheap because it is sampled.
  delete from public.signup_attempts
  where window_start < now() - interval '1 day'
    and random() < 0.02;

  return v_attempts <= p_limit;
end;
$$;

revoke all on function public.register_signup_attempt(text, text, integer, integer)
  from public;
grant execute on function public.register_signup_attempt(text, text, integer, integer)
  to anon, authenticated;
