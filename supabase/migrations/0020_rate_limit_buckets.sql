-- Referral links, step 5: let the join page have its own rate-limit buckets.
--
-- /join/[slug] counts three things that /signup does not, and must not share
-- its allowance with the invite-code path:
--
--   join_ip     100/h, sending a sign-in link from a join page
--   join_email    5/h, the same, per address
--   join_miss    20/h, referral_link_status() misses, to bound the cost of
--                 somebody walking through candidate slugs
--
-- check_rate_limit() takes the bucket as text, so the app side needed no
-- migration — but 0003 restricts the value in TWO places, and both have to be
-- widened or the join page cannot rate-limit anything:
--
--   1. the guard inside check_rate_limit() (0003:57), which raises 22023
--   2. the CHECK constraint on signup_attempts.bucket (0003:17), which the
--      INSERT would hit with 23514 even after the guard was widened
--
-- Only the first was reported. Widening one without the other just moves the
-- failure from the raise to the insert, and the app surfaces both as the same
-- "we could not check that just now".
--
-- No 42P13 risk: the function's signature and return type are unchanged, so
-- create or replace is exactly the right tool here.

-- ---------------------------------------------------------------------------
-- 1. The table constraint
--
-- A CHECK cannot be widened in place; it has to be dropped and re-added. The
-- original was written inline and therefore carries whatever name Postgres
-- generated for it — almost certainly signup_attempts_bucket_check, but this
-- looks the name up in the catalog rather than betting on the convention,
-- because a wrong guess here fails the migration half way through.
--
-- The replacement is named explicitly, so the next person widening it does not
-- have to do this dance again.
-- ---------------------------------------------------------------------------
do $$
declare
  v_name text;
begin
  select con.conname
    into v_name
    from pg_constraint con
    join pg_class rel on rel.oid = con.conrelid
    join pg_namespace nsp on nsp.oid = rel.relnamespace
   where nsp.nspname = 'public'
     and rel.relname = 'signup_attempts'
     and con.contype = 'c'
     and pg_get_constraintdef(con.oid) like '%bucket%'
   limit 1;

  if v_name is not null then
    execute format(
      'alter table public.signup_attempts drop constraint %I',
      v_name
    );
  end if;
end
$$;

alter table public.signup_attempts
  add constraint signup_attempts_bucket_known
  check (bucket in ('ip', 'email', 'join_ip', 'join_email', 'join_miss'));

comment on column public.signup_attempts.bucket is
  'Which allowance this row counts. The list is closed on purpose: a free-text bucket would let a careless caller fragment counting and silently defeat the limit.';

-- ---------------------------------------------------------------------------
-- 2. The function
--
-- Reproduced in full from 0003, with ONE line changed: the bucket list in the
-- guard below. Everything else — the signature, the pinned search_path, the
-- digest check, the window arithmetic, the upsert, the key-scoped cleanup, the
-- return — is as it was.
--
-- Original comment, unchanged:
--
-- The only entry point. Increments a counter and reports whether the caller is
-- still under the limit. Fixed windows (not sliding) keep this to one atomic
-- upsert.
--
-- `anon` must be able to execute it: the signup form runs before a session
-- exists. A browser calling it directly can only exhaust its own bucket — it
-- cannot read, reset or enumerate counters. That now covers join_miss too,
-- which is the point: the join page calls it while signed out.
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
  -- The one changed line. Kept in step with signup_attempts_bucket_known
  -- above: the guard gives a caller a clear 22023 instead of a constraint
  -- violation naming a constraint they cannot see.
  if p_bucket not in ('ip', 'email', 'join_ip', 'join_email', 'join_miss') then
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

-- Re-applied verbatim. create or replace preserves existing grants, so these
-- are belt and braces rather than strictly required — and they are what makes
-- this file safe to run on a database where 0003 was never applied.
revoke all on function public.check_rate_limit(text, text, integer, integer)
  from public;
grant execute on function public.check_rate_limit(text, text, integer, integer)
  to anon, authenticated;
