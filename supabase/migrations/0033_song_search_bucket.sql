-- A rate-limit bucket for the song-search fallback.
--
-- WRITTEN 2026-11-16. NOT APPLIED. Test 20 is for AFTER it is applied.
--
-- WHY. The pinned-song search on /profile asks Apple's search service straight
-- from the browser. Production showed it failing on iOS Safari with no readable
-- response (Sentry, failure_class=network, about a second after the request).
-- The fix is a SERVER FALLBACK: when the browser's own request fails the way a
-- blocked or unreachable one does (a network failure or our timeout), the app
-- asks its own route, POST /api/song-search, which asks Apple from the server.
--
-- That route is a door the app opens onto Apple, and every member who reaches it
-- shares ONE address as far as Apple can tell (Apple throttles per IP, at about
-- twenty a minute), so it has to be limited per MEMBER or one person typing, or
-- one script, can use up the allowance for everybody. The limiter already exists,
-- check_rate_limit(), and takes the bucket as text, so this needs no new
-- function and no new table. It does need the bucket NAME added to the two
-- places 0003 restricts it, exactly as 0020 did for the join page:
--
--   1. the guard inside check_rate_limit(), which raises 22023
--   2. the CHECK constraint on signup_attempts.bucket, which the INSERT would hit
--      with 23514 even after the guard was widened
--
-- Widening one without the other only moves the failure from the raise to the
-- insert, and the app reports both as the same "could not check just now". Both
-- are done here, in one transaction, so they cannot be left out of step.
--
-- THE BUCKET
--
--   song_search   15 per 60 seconds, per member (the app keys it on an HMAC of
--                 the member's id, never the id itself). The numbers live in
--                 the app (src/lib/profile/constants.ts), not here; this file
--                 only makes the name legal.
--
-- Until this is applied the route answers "could not check" for everybody, which
-- the screen treats as a failed fallback: it shows the same "Couldn't search
-- just now. Type it in instead." it always has. Nothing breaks; the fallback is
-- simply off.
--
-- No 42P13 risk: the function's signature and return type are unchanged, so
-- create or replace is the right tool. Grants are re-applied as 0020 did.

begin;

-- ---------------------------------------------------------------------------
-- 1. The table constraint
--
-- A CHECK cannot be widened in place; it has to be dropped and re-added. 0020
-- named its replacement (signup_attempts_bucket_known), so the name is known,
-- but this still looks it up in the catalog and drops EVERY check on the table
-- that mentions the bucket, because a wrong guess here fails the migration half
-- way through and a leftover older check would keep rejecting the new name.
-- ---------------------------------------------------------------------------
do $$
declare
  v_name text;
begin
  for v_name in
    select con.conname
      from pg_constraint con
      join pg_class rel on rel.oid = con.conrelid
      join pg_namespace nsp on nsp.oid = rel.relnamespace
     where nsp.nspname = 'public'
       and rel.relname = 'signup_attempts'
       and con.contype = 'c'
       and pg_get_constraintdef(con.oid) like '%bucket%'
  loop
    execute format(
      'alter table public.signup_attempts drop constraint %I',
      v_name
    );
  end loop;
end
$$;

alter table public.signup_attempts
  add constraint signup_attempts_bucket_known
  check (bucket in (
    'ip', 'email', 'join_ip', 'join_email', 'join_miss', 'song_search'
  ));

comment on column public.signup_attempts.bucket is
  'Which allowance this row counts. The list is closed on purpose: a free-text bucket would let a careless caller fragment counting and silently defeat the limit. Widened in 0020 (join page) and 0033 (song search); the guard in check_rate_limit() must list the same names.';

-- ---------------------------------------------------------------------------
-- 2. The function
--
-- Reproduced in full from 0020, with ONE line changed: the bucket list in the
-- guard. Everything else (the signature, the pinned search_path, the digest
-- check, the window arithmetic, the upsert, the key-scoped cleanup, the return)
-- is as it was.
--
-- Original comment, unchanged:
--
-- The only entry point. Increments a counter and reports whether the caller is
-- still under the limit. Fixed windows (not sliding) keep this to one atomic
-- upsert.
--
-- `anon` must be able to execute it: the signup form and the join page run
-- before a session exists. A browser calling it directly can only exhaust its
-- own bucket: it cannot read, reset or enumerate counters. That holds for
-- song_search too, because the app keys it on a digest only the server can
-- compute, so nobody can name another member's counter.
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
  if p_bucket not in (
    'ip', 'email', 'join_ip', 'join_email', 'join_miss', 'song_search'
  ) then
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
-- are belt and braces rather than strictly required.
revoke all on function public.check_rate_limit(text, text, integer, integer)
  from public;
grant execute on function public.check_rate_limit(text, text, integer, integer)
  to anon, authenticated;

commit;
