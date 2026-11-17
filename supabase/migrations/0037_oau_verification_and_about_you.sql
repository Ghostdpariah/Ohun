-- OAU verification, the richer profile ("About you"), and everything that shows them.
--
-- WRITTEN 2026-11-17. NOT APPLIED. For review. The app does not call anything here
-- yet: every screen, action and message is written after this is approved
-- (docs/WORKFLOW.md), with test 24 run against it first.
--
-- APPLY AFTER 0033, 0035 and 0036. It replaces check_rate_limit() from 0033 (so 0033
-- must already be there, or its song_search bucket would be dropped by a later 0033),
-- it reads the key table 0035 creates, and it replaces export_my_data() from 0036.
--
-- ===========================================================================
-- 1. WHAT "VERIFIED" MEANS, in the words the app must use
-- ===========================================================================
-- It means: this account's holder received a one-time code at an address ending in
-- @student.oauife.edu.ng, and typed it back. It does NOT mean they are enrolled now
-- (mailboxes can outlive enrolment), that they are who their name says, or that they
-- are 18. CLAUDE.md hard rule 6 and docs/DECISIONS.md (the M4 ruling "NO verified
-- badge") both say the opposite and have to be amended before this ships; the
-- amended wording is in the report that goes with this migration. The members of
-- the app are still "Invited members"; a verified one is "OAU email verified".
--
-- ===========================================================================
-- 2. THE TRUST MODEL, and why every writer needs the server key
-- ===========================================================================
-- The server (not the database) generates the code, checks the domain, normalises
-- the address, and sends the email. The database stores only HASHES that the server
-- computed with its pepper: a hash of the student email and a hash of the code. It
-- never sees either in the clear.
--
-- That has one consequence that decides the whole shape. The database cannot check
-- the domain, cannot check the code was ever emailed, and cannot tell a hash the
-- server made from one a member made up. The anon key is public, so any member can
-- call any function in this file directly, from a browser, without the app. If
-- request_oau_code() were open to members, a member could submit a made-up email
-- hash and a code hash they chose themselves, then "verify" with the matching hash,
-- and be marked verified without ever owning a student mailbox.
--
-- So request_oau_code() is the one function that CREATES something to be verified,
-- and it answers only to the server's key (p_key), the same server-only key 0035
-- uses for notification_recipients() (the environment variable
-- NOTIFY_RECIPIENTS_KEY; the database holds only its SHA-256 hash in
-- private.notify_key). Without it: server_key_invalid (P0073). Nobody can make a
-- pending row, so nobody can verify without a code the server issued.
-- verify_oau_code() needs no key: a member cannot compute the code's hash (it
-- needs the pepper), so a direct call can only spend their own five attempts.
--
-- Reusing the one key means no second setup chore; the cost is that a leaked key
-- opens both the manager addresses (0035) and verification. They are the same trust
-- boundary (the server's own environment), so that is accepted, and a second key is
-- one more table row and one more variable if you would rather have it.
-- If the key is not set up, nothing can be verified: the app says so.
--
-- ===========================================================================
-- 3. THE FLOW AND ITS RULES
-- ===========================================================================
--   request_oau_code(key, email_hash, code_hash, email_hint)   the server, as the member
--     * a member who is not suspended and is not already verified (already_verified,
--       P0074);
--     * 60 SECONDS between codes for the same member (oau_cooldown, P0075);
--     * one pending code per member: a new request replaces the old one, resets the
--       attempts, and starts 10 MINUTES of life;
--     * nothing is said about whether the email is already used: that would let
--       anybody ask "does this student have an account?" by typing their address.
--       The collision is found at verify time, by somebody who has just proved they
--       own the mailbox.
--   verify_oau_code(code_hash)                                  the server, as the member
--     * returns a STATUS rather than raising, because a wrong attempt must be COUNTED
--       and a raised exception would roll the count back. Statuses: verified, wrong
--       (with attempts_left), locked (5 wrong, the code is dead, ask for a new one),
--       expired, taken (that student email already verified another account),
--       no_pending, already_verified. A correct code after 5 wrong is still locked.
--     * the pending row is locked (FOR UPDATE) so two attempts at once cannot both
--       be the fifth.
--   my_oau_status()                                             the screens
--     * verified, when, whether a code is pending, the MASKED address ("t•••@student
--       .oauife.edu.ng"), when it expires, when a new one may be asked for, and how
--       many attempts are left. The mask is first character plus the domain, built by
--       the server and kept so the code screen can show it after a reload; it is the
--       only trace of the address, and it goes with the pending row.
--
-- RATE LIMITS, TWO BUCKETS. oau_code and oau_email are added to the bucket guard AND
-- the table CHECK together, as 0020 did. Before it asks the database for a code the app
-- calls check_rate_limit('oau_code', ...) keyed on an HMAC of the member's id (decided:
-- 5 an hour), and check_rate_limit('oau_email', ...) keyed on the student email HASH
-- (decided: 3 an hour), so nobody can use the app to flood one student's inbox from
-- many accounts. The email bucket's key is the same hash the database stores in
-- private.oau_verified_emails, and a signup_attempts row lives about a day. The
-- 60-second cooldown and the five-attempt cap are the database's own and do not depend
-- on the app calling the limiter.
--
-- ===========================================================================
-- 4. ONE STUDENT EMAIL, ONE ACCOUNT
-- ===========================================================================
-- private.oau_verified_emails has the email hash as its primary key and the member
-- as a unique column. It references profiles ON DELETE CASCADE, so DELETING the
-- account frees the email (the account-deletion path of 0036 needs nothing new).
-- SUSPENDING does not: a suspended profile still exists, so its row stays, and the
-- student email cannot verify a second account. The same address typed in another
-- case or with spaces is the same address only if the SERVER normalises it before it
-- hashes it (lowercase, trimmed), which is the app's job.
--
-- WHAT ONLY THE APP CAN ENFORCE, so it must: the address ends exactly in
-- @student.oauife.edu.ng; and, because Microsoft 365 delivers "name+anything@" to
-- "name@", the local part must be refused if it contains a plus sign, or one student
-- could verify as many accounts as they like. The database cannot see an address.
--
-- ===========================================================================
-- 5. THE COLUMNS AND THEIR GRANTS
-- ===========================================================================
-- profiles gains oau_verified_at (NO client grant: only verify_oau_code() writes it,
-- and the owner can read their own row through the existing select policy), and five
-- optional fields a member may edit with COLUMN-LEVEL grants, like the handles in
-- 0027:
--   course        text, 1 to 60 characters, free text (the app suggests from a list)
--   level         100L to 600L or Postgraduate
--   music_skills  at most 4 of Sing, Rap, Produce, DJ, Guitar, Keys, Drums,
--                 Write songs, Just listen; each at most once
--   prompt_key    one of party_song, overnight_queue, underrated_song, teach_me
--   prompt_answer 1 to 120 characters
-- prompt_key and prompt_answer are both set or both null: a prompt with no answer
-- would draw a question and nothing under it. None of them has control characters.
-- Every closed set has a CHECK; the grant is the only way in, and the profile
-- policies are unchanged.
--
-- Typed fields (course, the answer) are reportable through the existing
-- "Something else" reason of a person report; no new report type is needed.
--
-- ===========================================================================
-- 6. WHAT CHANGES IN WHAT PEOPLE SEE
-- ===========================================================================
--   my_matches()        +2 for a verified candidate, ADDED AFTER the music test so it
--                       cannot admit anybody (docs/DECISIONS.md: a candidate
--                       qualifies on a shared artist, song or genre, and intent never
--                       admits). Two shared genres weigh the same, one shared song
--                       (4) outweighs it. The reason text is untouched and never
--                       mentions verification. The score is frozen with the 24-hour
--                       cache, so a member who verifies moves up at the next rebuild.
--                       Returns six more columns: verified, course, level,
--                       music_skills, prompt_key, prompt_answer.
--   match_detail()      the same six columns.
--   my_connections()    the same six columns.
--   artist_oau_verified(artist_id)   for the badge on an artist page, which is not
--                       reachable through any of the above. A hidden (suspended or
--                       blocked) artist reads false.
--   export_my_data()    the profile section also holds oau_verified_at and the five
--                       fields; never the student email or its hash.
-- decide_match() is unchanged: the mutual screen has the card's own fields already.
-- The five fields are visible to every member who is shown that person's card, the same
-- audience as the name and genres; the student email and its hash are visible to nobody.
--
-- ERROR CODES. P0073 server_key_invalid, P0074 already_verified, P0075 oau_cooldown
-- (P0072 was the last, 0036). Malformed hashes and masks are 22023, as
-- check_rate_limit's guard does. It reuses not_a_member (P0031).
--
-- LEFT ALONE ON PURPOSE. Expired and abandoned pending rows are not swept: there is at
-- most one per member, it holds two hashes and a masked address, a new request
-- replaces it, and deleting the account deletes it. If you want them swept, it is one
-- more statement in the nightly job.

begin;

create schema if not exists private;

-- ---------------------------------------------------------------------------
-- 1. profiles: the verification date and the five About-you fields
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists oau_verified_at timestamptz,
  add column if not exists course text,
  add column if not exists level text,
  add column if not exists music_skills text[] not null default '{}',
  add column if not exists prompt_key text,
  add column if not exists prompt_answer text;

comment on column public.profiles.oau_verified_at is
  'When this account passed the OAU student-email check, or null. Written only by verify_oau_code(): it is in no column grant. Readable by its owner through profiles_select_own; everybody else gets a boolean through my_matches(), match_detail(), my_connections() and artist_oau_verified().';
comment on column public.profiles.course is
  'The course the member studies, free text, 1 to 60 characters, optional. The app suggests from a third-party list of OAU courses and accepts anything.';
comment on column public.profiles.level is
  '100L to 600L or Postgraduate, optional.';
comment on column public.profiles.music_skills is
  'At most four of Sing, Rap, Produce, DJ, Guitar, Keys, Drums, Write songs, Just listen; each at most once.';
comment on column public.profiles.prompt_key is
  'Which of the four prompts the member answered: party_song, overnight_queue, underrated_song or teach_me. Set or null together with prompt_answer.';
comment on column public.profiles.prompt_answer is
  'The member''s answer to the prompt, 1 to 120 characters. Set or null together with prompt_key.';

alter table public.profiles drop constraint if exists profiles_course_shape;
alter table public.profiles
  add constraint profiles_course_shape
  check (
    course is null
    or (
      char_length(course) <= 60
      and btrim(course) <> ''
      and course !~ '[[:cntrl:]]'
    )
  );

alter table public.profiles drop constraint if exists profiles_level_known;
alter table public.profiles
  add constraint profiles_level_known
  check (
    level is null
    or level in ('100L', '200L', '300L', '400L', '500L', '600L', 'Postgraduate')
  );

alter table public.profiles drop constraint if exists profiles_music_skills_max;
alter table public.profiles
  add constraint profiles_music_skills_max
  check (
    cardinality(music_skills) <= 4
    and (cardinality(music_skills) = 0 or array_ndims(music_skills) = 1)
  );

alter table public.profiles drop constraint if exists profiles_music_skills_known;
alter table public.profiles
  add constraint profiles_music_skills_known
  check (
    music_skills <@ array[
      'Sing', 'Rap', 'Produce', 'DJ', 'Guitar', 'Keys', 'Drums',
      'Write songs', 'Just listen'
    ]::text[]
  );

-- Each skill at most once. A CHECK cannot hold a subquery, but the set is closed, so
-- "no duplicates" is "the count of members present equals the length".
alter table public.profiles drop constraint if exists profiles_music_skills_distinct;
alter table public.profiles
  add constraint profiles_music_skills_distinct
  check (
    cardinality(music_skills) = (
        (case when 'Sing' = any (music_skills) then 1 else 0 end)
      + (case when 'Rap' = any (music_skills) then 1 else 0 end)
      + (case when 'Produce' = any (music_skills) then 1 else 0 end)
      + (case when 'DJ' = any (music_skills) then 1 else 0 end)
      + (case when 'Guitar' = any (music_skills) then 1 else 0 end)
      + (case when 'Keys' = any (music_skills) then 1 else 0 end)
      + (case when 'Drums' = any (music_skills) then 1 else 0 end)
      + (case when 'Write songs' = any (music_skills) then 1 else 0 end)
      + (case when 'Just listen' = any (music_skills) then 1 else 0 end)
    )
  );

alter table public.profiles drop constraint if exists profiles_prompt_key_known;
alter table public.profiles
  add constraint profiles_prompt_key_known
  check (
    prompt_key is null
    or prompt_key in (
      'party_song', 'overnight_queue', 'underrated_song', 'teach_me'
    )
  );

alter table public.profiles drop constraint if exists profiles_prompt_answer_shape;
alter table public.profiles
  add constraint profiles_prompt_answer_shape
  check (
    prompt_answer is null
    or (
      char_length(prompt_answer) <= 120
      and btrim(prompt_answer) <> ''
      and prompt_answer !~ '[[:cntrl:]]'
    )
  );

alter table public.profiles drop constraint if exists profiles_prompt_pair;
alter table public.profiles
  add constraint profiles_prompt_pair
  check ((prompt_key is null) = (prompt_answer is null));

-- Additive: Postgres merges column privileges, so the earlier grants stay. Note what
-- is NOT listed: oau_verified_at.
grant update (course, level, music_skills, prompt_key, prompt_answer)
  on public.profiles to authenticated;

-- ---------------------------------------------------------------------------
-- 2. The two private tables. Hashes only: there is no column that could hold an
--    email, and test 24 asserts the column lists.
-- ---------------------------------------------------------------------------
create table if not exists private.oau_pending (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  email_hash text not null,
  code_hash text not null,
  email_hint text not null,
  sent_at timestamptz not null default now(),
  expires_at timestamptz not null,
  attempts smallint not null default 0,
  constraint oau_pending_email_hash_shape check (email_hash ~ '^[0-9a-f]{64}$'),
  constraint oau_pending_code_hash_shape check (code_hash ~ '^[0-9a-f]{64}$'),
  constraint oau_pending_hint_shape
    check (email_hint ~ '^.•••@student\.oauife\.edu\.ng$'),
  constraint oau_pending_attempts_range check (attempts between 0 and 5)
);

comment on table private.oau_pending is
  'One pending verification per member: an HMAC of the student email, an HMAC of the code, the masked address for the code screen, and the counters. Written only by request_oau_code() and verify_oau_code(). No client grants.';

alter table private.oau_pending enable row level security;
revoke all on private.oau_pending from public;
revoke all on private.oau_pending from anon, authenticated;

create table if not exists private.oau_verified_emails (
  email_hash text primary key,
  user_id uuid not null unique references public.profiles (id) on delete cascade,
  verified_at timestamptz not null default now(),
  constraint oau_verified_email_hash_shape check (email_hash ~ '^[0-9a-f]{64}$')
);

comment on table private.oau_verified_emails is
  'Which student-email hash verified which account. The primary key on the hash is what makes one student email verify one account. Deleting the account deletes the row (the email is freed); suspending it does not. No client grants.';

alter table private.oau_verified_emails enable row level security;
revoke all on private.oau_verified_emails from public;
revoke all on private.oau_verified_emails from anon, authenticated;

-- ---------------------------------------------------------------------------
-- The server key check, shared by every function that has to be the server's.
-- It reads the hash 0035 stores. No grants.
-- ---------------------------------------------------------------------------
create or replace function private.assert_server_key(p_key text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(p_key, '') = ''
     or not exists (
       select 1
         from private.notify_key k
        where k.key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex')
     ) then
    raise exception 'server_key_invalid' using errcode = 'P0073';
  end if;
end;
$$;

comment on function private.assert_server_key(text) is
  'Raises server_key_invalid (P0073) unless the SHA-256 of p_key equals the hash stored in private.notify_key (0035). Used by request_oau_code(). No grants.';

revoke all on function private.assert_server_key(text) from public;
revoke all on function private.assert_server_key(text) from anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. The rate-limit bucket, widened with its CHECK (per 0020 and 0033)
--
-- Reproduced from 0033 with ONE change, the bucket list, in BOTH places: the
-- table CHECK and the guard inside check_rate_limit(). 0033 must be applied first.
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
    'ip', 'email', 'join_ip', 'join_email', 'join_miss', 'song_search',
    'oau_code', 'oau_email'
  ));

comment on column public.signup_attempts.bucket is
  'Which allowance this row counts. The list is closed on purpose: a free-text bucket would let a careless caller fragment counting and silently defeat the limit. Widened in 0020 (join page), 0033 (song search) and 0037 (OAU code requests, per member and per student email); the guard in check_rate_limit() must list the same names.';

-- ---------------------------------------------------------------------------
-- The function
--
-- Reproduced in full from 0033, with ONE list changed: the bucket list in the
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
  -- The one changed list (0037 added oau_code and oau_email). Kept in step with
  -- signup_attempts_bucket_known above: the guard gives a caller a clear 22023 instead of a constraint
  -- violation naming a constraint they cannot see.
  if p_bucket not in (
    'ip', 'email', 'join_ip', 'join_email', 'join_miss', 'song_search',
    'oau_code', 'oau_email'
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

-- ---------------------------------------------------------------------------
-- 4. The verification functions
-- ---------------------------------------------------------------------------
create or replace function public.request_oau_code(
  p_key text,
  p_email_hash text,
  p_code_hash text,
  p_email_hint text
)
returns table (
  code_expires_at timestamptz,
  resend_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_sent timestamptz;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  -- The caller must be the server. See the header, section 2.
  perform private.assert_server_key(p_key);

  if p_email_hash is null or p_email_hash !~ '^[0-9a-f]{64}$'
     or p_code_hash is null or p_code_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_hash' using errcode = '22023';
  end if;

  if p_email_hint is null
     or p_email_hint !~ '^.•••@student\.oauife\.edu\.ng$' then
    raise exception 'invalid_hint' using errcode = '22023';
  end if;

  if exists (
    select 1
      from public.profiles p
     where p.id = v_me
       and p.oau_verified_at is not null
  ) then
    raise exception 'already_verified' using errcode = 'P0074';
  end if;

  select o.sent_at
    into v_sent
    from private.oau_pending o
   where o.user_id = v_me
     for update;

  if v_sent is not null and v_sent > now() - interval '60 seconds' then
    raise exception 'oau_cooldown' using errcode = 'P0075';
  end if;

  insert into private.oau_pending
    (user_id, email_hash, code_hash, email_hint, sent_at, expires_at, attempts)
  values
    (v_me, p_email_hash, p_code_hash, p_email_hint, now(),
     now() + interval '10 minutes', 0)
  on conflict (user_id) do update
    set email_hash = excluded.email_hash,
        code_hash = excluded.code_hash,
        email_hint = excluded.email_hint,
        sent_at = excluded.sent_at,
        expires_at = excluded.expires_at,
        attempts = 0;

  return query
    select o.expires_at, o.sent_at + interval '60 seconds'
      from private.oau_pending o
     where o.user_id = v_me;
end;
$$;

comment on function public.request_oau_code(text, text, text, text) is
  'The SERVER, as the member, with the server key. Stores hashes of the student email and of the code, and the masked address, and starts 10 minutes. 60 seconds between codes (P0075), not if already verified (P0074), wrong key P0073, not a member P0031, malformed hash or mask 22023. Says nothing about whether the email is already used.';

revoke all on function public.request_oau_code(text, text, text, text) from public;
revoke all on function public.request_oau_code(text, text, text, text) from anon;
grant execute on function public.request_oau_code(text, text, text, text) to authenticated;

create or replace function public.verify_oau_code(p_code_hash text)
returns table (
  status text,
  attempts_left integer
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_row private.oau_pending%rowtype;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  if p_code_hash is null or p_code_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_hash' using errcode = '22023';
  end if;

  if exists (
    select 1
      from public.profiles p
     where p.id = v_me
       and p.oau_verified_at is not null
  ) then
    return query select 'already_verified'::text, 0;
    return;
  end if;

  -- Locked, so two attempts at once cannot both be the fifth.
  select o.*
    into v_row
    from private.oau_pending o
   where o.user_id = v_me
     for update;

  if not found then
    return query select 'no_pending'::text, 0;
    return;
  end if;

  if v_row.expires_at <= now() then
    delete from private.oau_pending o where o.user_id = v_me;
    return query select 'expired'::text, 0;
    return;
  end if;

  -- Five wrong codes kill the code, and a correct one after that is refused too.
  if v_row.attempts >= 5 then
    return query select 'locked'::text, 0;
    return;
  end if;

  if v_row.code_hash <> p_code_hash then
    -- A returned status, not a raise: this count has to be committed.
    update private.oau_pending o
       set attempts = o.attempts + 1
     where o.user_id = v_me;

    if v_row.attempts + 1 >= 5 then
      return query select 'locked'::text, 0;
    else
      return query select 'wrong'::text, 5 - (v_row.attempts + 1);
    end if;

    return;
  end if;

  begin
    insert into private.oau_verified_emails (email_hash, user_id)
    values (v_row.email_hash, v_me);
  exception
    when unique_violation then
      -- That student email already verified another account (a suspended one
      -- included). The code is spent: ask for a different address.
      delete from private.oau_pending o where o.user_id = v_me;
      return query select 'taken'::text, 0;
      return;
  end;

  update public.profiles p
     set oau_verified_at = now()
   where p.id = v_me;

  delete from private.oau_pending o where o.user_id = v_me;

  return query select 'verified'::text, 0;
end;
$$;

comment on function public.verify_oau_code(text) is
  'The SERVER, as the member. Returns a status (verified, wrong with attempts_left, locked, expired, taken, no_pending, already_verified) instead of raising, so a wrong attempt is counted. Needs no key: only the server can compute the code hash. Marks the profile verified and records the email hash, which is unique.';

revoke all on function public.verify_oau_code(text) from public;
revoke all on function public.verify_oau_code(text) from anon;
grant execute on function public.verify_oau_code(text) to authenticated;

create or replace function public.my_oau_status()
returns table (
  verified boolean,
  verified_at timestamptz,
  pending boolean,
  email_hint text,
  code_expires_at timestamptz,
  resend_at timestamptz,
  attempts_left integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  return query
    select
      (p.oau_verified_at is not null),
      p.oau_verified_at,
      (o.user_id is not null and o.expires_at > now()),
      case when o.user_id is not null and o.expires_at > now() then o.email_hint end,
      case when o.user_id is not null and o.expires_at > now() then o.expires_at end,
      case when o.user_id is not null and o.expires_at > now()
           then o.sent_at + interval '60 seconds' end,
      case when o.user_id is not null and o.expires_at > now()
           then greatest(5 - o.attempts, 0)::integer end
      from public.profiles p
      left join private.oau_pending o on o.user_id = p.id
     where p.id = v_me;
end;
$$;

comment on function public.my_oau_status() is
  'The caller''s own verification state: verified and when, and whether a code is pending with the MASKED address, when it expires, when a new one may be asked for and how many attempts are left. Never the address or either hash.';

revoke all on function public.my_oau_status() from public;
revoke all on function public.my_oau_status() from anon;
grant execute on function public.my_oau_status() to authenticated;

-- ---------------------------------------------------------------------------
-- 5. The artist page's badge
--
-- Not reachable through my_matches(), match_detail() or my_connections(): an artist
-- page is for any member, not only a match. A hidden artist (suspended or blocked)
-- reads false, the same answer as "not verified", so it teaches nothing.
-- ---------------------------------------------------------------------------
create or replace function public.artist_oau_verified(p_artist_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  return coalesce((
    select (p.oau_verified_at is not null)
      from public.artists a
      join public.profiles p on p.id = a.id
     where a.id = p_artist_id
       and not private.is_hidden_from_me(a.id)
  ), false);
end;
$$;

comment on function public.artist_oau_verified(uuid) is
  'Members only. Whether this artist has passed the OAU check, for the badge on the artist page. False for an unknown or hidden (suspended or blocked) artist.';

revoke all on function public.artist_oau_verified(uuid) from public;
revoke all on function public.artist_oau_verified(uuid) from anon;
grant execute on function public.artist_oau_verified(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. my_matches(), match_detail() and my_connections(), replaced
--
-- A function's result type cannot be changed in place, so each is dropped and
-- created again with its grants. The bodies are the latest ones (my_matches and
-- match_detail from 0030, my_connections from 0029) with exactly the changes
-- named in the header: the verified bonus in my_matches, and the six new
-- columns on all three. Nothing else in them moved.
-- ---------------------------------------------------------------------------
drop function if exists public.my_matches();

create function public.my_matches()
returns table (
  offer_id uuid,
  rank integer,
  display_name text,
  photo_path text,
  reason text,
  genres text[],
  intents text[],
  verified boolean,
  course text,
  level text,
  music_skills text[],
  prompt_key text,
  prompt_answer text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_my_genres text[];
  v_my_intents text[];
  v_fresh boolean;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  -- Reciprocity, ruling 1: browsing requires a photo, not only appearing.
  if not exists (
    select 1
      from public.profile_photos pp
     where pp.user_id = v_me
       and pp.visibility = 'everyone'
  ) then
    raise exception 'no_photo'
      using errcode = 'P0046',
            hint = 'Add a photo visible to everyone before browsing matches.';
  end if;

  select p.genres, p.intents
    into v_my_genres, v_my_intents
    from public.profiles p
   where p.id = v_me;

  perform pg_advisory_xact_lock(hashtextextended(v_me::text, 0));

  select exists (
    select 1
      from public.match_offers mo
     where mo.viewer_id = v_me
       and mo.computed_at > now() - interval '24 hours'
  ) into v_fresh;

  if not v_fresh then
    delete from public.match_offers mo where mo.viewer_id = v_me;

    insert into public.match_offers
      (viewer_id, candidate_id, rank, score, reason)
    with my_artists as (
      select af.artist_id
        from public.artist_follows af
       where af.user_id = v_me
         -- 0030: a suspended artist is not a shared interest. Follows survive a
         -- suspension (it deletes nothing), so without this they would still
         -- score, and still be named, in people's stacks.
         and not private.is_hidden_from_me(af.artist_id)
    ),
    my_songs as (
      -- source_id when the song came from a catalogue, a normalised
      -- title+artist otherwise, so a hand-typed song still matches the same
      -- hand-typed song. pinned_songs_source_consistent (0008) guarantees the
      -- pair agrees, so this cannot silently build a key from half a row.
      select case
               when ps.source_id is not null
                 then ps.source || ':' || ps.source_id
               else lower(btrim(ps.title)) || '|' || lower(btrim(ps.artist))
             end as song_key
        from public.pinned_songs ps
       where ps.user_id = v_me
    ),
    candidates as (
      select p.id, p.genres as cand_genres, p.intents as cand_intents,
             (p.oau_verified_at is not null) as cand_verified
        from public.profiles p
       where p.id <> v_me
         -- M5: nobody in a blocked pair appears in the other's stack. Active
         -- blocks (is_hidden_from_me) AND any pair that has EVER had a block:
         -- an unblocked pair that never decided would otherwise reappear in
         -- each other's stack, where a swipe could never become a match,
         -- because decide_match() refuses to make an ever-blocked pair mutual.
         -- A card that cannot lead anywhere must not be shown.
         and not private.is_hidden_from_me(p.id)
         and not private.ever_blocked_pair(v_me, p.id)
         and p.display_name_set
         and exists (
           select 1
             from public.profile_photos pp
            where pp.user_id = p.id
              and pp.visibility = 'everyone'
         )
         and not exists (
           select 1
             from public.match_decisions md
            where md.viewer_id = v_me
              and md.candidate_id = p.id
         )
    ),
    scored as (
      select
        c.id,
        c.cand_verified,
        (
          select count(*)
            from public.artist_follows af
           where af.user_id = c.id
             and af.artist_id in (select ma.artist_id from my_artists ma)
        )::integer as shared_artists,
        (
          select count(*)
            from public.pinned_songs ps
           where ps.user_id = c.id
             and (case
                    when ps.source_id is not null
                      then ps.source || ':' || ps.source_id
                    else lower(btrim(ps.title)) || '|' || lower(btrim(ps.artist))
                  end) in (select s.song_key from my_songs s)
        )::integer as shared_songs,
        (
          select count(*)
            from unnest(c.cand_genres) g
           where g = any(v_my_genres)
        )::integer as shared_genres,
        (
          select count(*)
            from unnest(c.cand_intents) i
           where i = any(v_my_intents)
        )::integer as shared_intents
        from candidates c
    ),
    qualified as (
      select
        s.id,
        s.shared_artists,
        s.shared_songs,
        s.shared_genres,
        -- WEIGHTS, and why they are deliberately not flat.
        --
        -- A shared pinned SONG is the rarest signal there is: three slots
        -- each, so an overlap is almost always deliberate. A shared followed
        -- ARTIST is specific but cheaper, because nothing caps how many
        -- artists somebody follows. A shared GENRE is the weakest by a long
        -- way: seven broad buckets, up to seven picks each, so two people
        -- with nothing in common still share one or two by chance. Weighting
        -- them equally let that coincidence outrank real affinity, which is
        -- what these numbers fix -- one shared song now beats four shared
        -- genres, and one shared artist beats three.
        --
        -- Intent stays capped at ONE point however many align, because it is
        -- a tiebreaker and not a signal. A larger bonus -- and a mutual
        -- meet_someone is the one that would earn it -- would let dating
        -- intent outrank music, which is the opposite of what this app is.
        -- The THRESHOLD below stays unweighted: any single shared music
        -- signal admits a candidate, and the weights only order them.
        --
        -- 0037, VERIFIED: +2 for an OAU-verified candidate, the weight of two
        -- shared genres. It is added HERE, after the music test below has decided
        -- who is admitted, so it can only reorder people who already qualify; a
        -- verified candidate with no shared artist, song or genre is still not in
        -- the stack, and music still decides the order (one shared song, 4, beats
        -- a verified person with nothing else). Frozen with the offer for the 24
        -- hours the stack is cached, like every other part of the score, so
        -- somebody who verifies today moves up when the stack is next rebuilt.
        (s.shared_artists * 3) + (s.shared_songs * 4) + s.shared_genres
          + least(s.shared_intents, 1)
          + case when s.cand_verified then 2 else 0 end as score
        from scored s
       -- Music only. Intent overlap never admits anybody on its own.
       where s.shared_artists + s.shared_songs + s.shared_genres >= 1
    )
    select
      v_me,
      q.id,
      row_number() over (order by q.score desc, q.id)::integer,
      q.score,
      -- First available, music only. Each branch names something both people
      -- chose, so none of it tells the viewer anything they did not already
      -- know about themselves.
      coalesce(
        (
          select 'You both follow ' || a.artist_name
            from public.artist_follows af
            join public.artists a on a.id = af.artist_id
           where af.user_id = q.id
             -- 0030: never name a suspended artist.
             and not private.is_hidden_from_me(a.id)
             and af.artist_id in (
               select af2.artist_id
                 from public.artist_follows af2
                where af2.user_id = v_me
             )
           order by a.artist_name
           limit 1
        ),
        (
          select 'You both pinned ' || ps.title
            from public.pinned_songs ps
           where ps.user_id = q.id
             and (case
                    when ps.source_id is not null
                      then ps.source || ':' || ps.source_id
                    else lower(btrim(ps.title)) || '|' || lower(btrim(ps.artist))
                  end) in (
               select case
                        when ps2.source_id is not null
                          then ps2.source || ':' || ps2.source_id
                        else lower(btrim(ps2.title)) || '|' || lower(btrim(ps2.artist))
                      end
                 from public.pinned_songs ps2
                where ps2.user_id = v_me
             )
           order by ps.position
           limit 1
        ),
        (
          select 'You both like ' || g
            from public.profiles p3,
                 unnest(p3.genres) g
           where p3.id = q.id
             and g = any(v_my_genres)
           order by g
           limit 1
        )
      )
      from qualified q
     order by q.score desc, q.id
     limit 50;
  end if;

  return query
  select
    mo.id,
    mo.rank,
    p.display_name,
    (
      -- Lowest-numbered slot the viewer can actually see. Slot 1 is the
      -- primary, so this is slot 1 unless it is restricted.
      select pp.path
        from public.profile_photos pp
       where pp.user_id = mo.candidate_id
         and pp.visibility = 'everyone'
       order by pp.position
       limit 1
    ),
    mo.reason,
    p.genres,
    -- meet_someone is stripped unless the caller chose it too (0021).
    case
      when 'meet_someone' = any(v_my_intents) then p.intents
      else array_remove(p.intents, 'meet_someone')
    end,
    (p.oau_verified_at is not null),
    p.course,
    p.level,
    p.music_skills,
    p.prompt_key,
    p.prompt_answer
    from public.match_offers mo
    join public.profiles p on p.id = mo.candidate_id
   where mo.viewer_id = v_me
     and not exists (
       select 1
         from public.match_decisions md
        where md.viewer_id = v_me
          and md.candidate_id = mo.candidate_id
     )
     -- M5, and the one that matters most for the 24 hour cache: a block made
     -- AFTER this stack was built must apply to the offers already in it. The
     -- candidates CTE above only decides who gets cached; this decides who is
     -- shown, on every read, the same way decisions already are.
     and not private.is_hidden_from_me(mo.candidate_id)
     -- ...and a pair that has EVER had a block is filtered here too, not only
     -- when the stack is built. An offer cached before the block, and still
     -- cached after the unblock, is exactly the case that needs it.
     and not private.ever_blocked_pair(v_me, mo.candidate_id)
   order by mo.rank;
end;
$$;

comment on function public.my_matches() is
  'The caller''s ranked stack, built on demand and cached for 24 hours. Returns offer ids, never candidate ids. Requires the caller to have a photo set to everyone (P0046). Excludes anybody in a blocked pair, and any pair that has ever had a block, at build time and again on every read (0029); a suspended artist is neither scored nor named (0030). 0037: an OAU-verified candidate scores +2 (only among people who already share an artist, song or genre), and each row carries verified, course, level, music_skills, prompt_key and prompt_answer.';

revoke all on function public.my_matches() from public;
revoke all on function public.my_matches() from anon;
grant execute on function public.my_matches() to authenticated;

drop function if exists public.match_detail(uuid);

create function public.match_detail(p_offer_id uuid)
returns table (
  photo_paths text[],
  shared_artists jsonb,
  shared_songs jsonb,
  shared_genres text[],
  verified boolean,
  course text,
  level text,
  music_skills text[],
  prompt_key text,
  prompt_answer text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_candidate uuid;
  v_my_genres text[];
  v_cand_genres text[];
  v_verified boolean;
  v_course text;
  v_level text;
  v_skills text[];
  v_prompt_key text;
  v_prompt_answer text;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  select mo.candidate_id
    into v_candidate
    from public.match_offers mo
   where mo.id = p_offer_id
     and mo.viewer_id = v_me;

  -- A blocked pair is "no such offer", as in decide_match().
  if v_candidate is null or private.is_hidden_from_me(v_candidate) then
    raise exception 'offer_not_found'
      using errcode = 'P0047',
            hint = 'That card is no longer in your stack. Reload.';
  end if;

  if exists (
    select 1
      from public.match_decisions md
     where md.viewer_id = v_me
       and md.candidate_id = v_candidate
  ) then
    raise exception 'already_decided'
      using errcode = 'P0048',
            hint = 'A pass and a say-hi are both final.';
  end if;

  select p.genres into v_my_genres
    from public.profiles p
   where p.id = v_me;

  select p.genres, (p.oau_verified_at is not null), p.course, p.level,
         p.music_skills, p.prompt_key, p.prompt_answer
    into v_cand_genres, v_verified, v_course, v_level,
         v_skills, v_prompt_key, v_prompt_answer
    from public.profiles p
   where p.id = v_candidate;

  return query
  select
    array(
      select pp.path
        from public.profile_photos pp
       where pp.user_id = v_candidate
         and pp.visibility = 'everyone'
       order by pp.position
    ),
    coalesce(
      (
        select jsonb_agg(
                 jsonb_build_object(
                   'artist_id', s.artist_id,
                   'name', s.artist_name,
                   'photo_path', s.photo_path
                 )
                 order by s.artist_name, s.artist_id
               )
          from (
            select a.id as artist_id,
                   a.artist_name,
                   public.artist_photo_path(a.id) as photo_path
              from public.artist_follows cf
              join public.artist_follows mf on mf.artist_id = cf.artist_id
              join public.artists a on a.id = cf.artist_id
             where cf.user_id = v_candidate
               and mf.user_id = v_me
               -- 0030: a suspended artist is not a shared interest.
               and not private.is_hidden_from_me(a.id)
          ) s
      ),
      '[]'::jsonb
    ),
    coalesce(
      (
        select jsonb_agg(
                 jsonb_build_object(
                   'source_id', ps.source_id,
                   'title', ps.title,
                   'artist_name', ps.artist
                 )
                 order by ps.position
               )
          from public.pinned_songs ps
         where ps.user_id = v_candidate
           and (
             case
               when ps.source_id is not null
                 then ps.source || ':' || ps.source_id
               else lower(btrim(ps.title)) || '|' || lower(btrim(ps.artist))
             end
           ) in (
             select case
                      when ms.source_id is not null
                        then ms.source || ':' || ms.source_id
                      else lower(btrim(ms.title)) || '|' || lower(btrim(ms.artist))
                    end
               from public.pinned_songs ms
              where ms.user_id = v_me
           )
      ),
      '[]'::jsonb
    ),
    array(
      select g
        from unnest(v_cand_genres) g
       where g = any(v_my_genres)
       order by g
    ),
    v_verified,
    v_course,
    v_level,
    v_skills,
    v_prompt_key,
    v_prompt_answer;
end;
$$;

comment on function public.match_detail(uuid) is
  'The photos (Everyone only, slot order), the shared artists, songs and genres, and the profile fields (verified, course, level, music_skills, prompt_key, prompt_answer) behind one of the caller''s match offers. Never returns the candidate''s id; the photo paths carry it inside the path (accepted, docs/SECURITY.md). Not the caller''s offer, no such offer, or a blocked pair: P0047. Already decided: P0048. 0030: never lists a suspended artist among the artists you both follow. 0037: the profile fields.';

revoke all on function public.match_detail(uuid) from public;
revoke all on function public.match_detail(uuid) from anon;
grant execute on function public.match_detail(uuid) to authenticated;

drop function if exists public.my_connections();

create function public.my_connections()
returns table (
  connection_id uuid,
  display_name text,
  photo_path text,
  whatsapp text,
  instagram text,
  connected_at timestamptz,
  verified boolean,
  course text,
  level text,
  music_skills text[],
  prompt_key text,
  prompt_answer text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member'
      using errcode = 'P0031';
  end if;

  return query
  select
    mine.id,
    p.display_name,
    (
      select pp.path
        from public.profile_photos pp
       where pp.user_id = mine.candidate_id
         and pp.visibility in ('everyone', 'matches')
       order by pp.position
       limit 1
    ),
    p.whatsapp,
    p.instagram,
    greatest(mine.created_at, theirs.created_at),
    (p.oau_verified_at is not null),
    p.course,
    p.level,
    p.music_skills,
    p.prompt_key,
    p.prompt_answer
    from public.match_decisions mine
    join public.match_decisions theirs
      on theirs.viewer_id = mine.candidate_id
     and theirs.candidate_id = mine.viewer_id
     and theirs.decision = 'hi'
    join public.profiles p on p.id = mine.candidate_id
   where mine.viewer_id = v_me
     and mine.decision = 'hi'
     -- M5. A pair that has EVER had a block is excluded, whether or not the
     -- block is still active: a severed connection never returns. Blocking a
     -- connection therefore hides BOTH people's handles from BOTH people.
     and not private.ever_blocked_pair(mine.viewer_id, mine.candidate_id)
     -- Redundant today, because an active block is also an ever-block, and kept
     -- on purpose: suspension (0030) hides a member through this helper alone.
     and not private.is_hidden_from_me(mine.candidate_id)
   order by greatest(mine.created_at, theirs.created_at) desc;
end;
$$;

comment on function public.my_connections() is
  'The caller''s mutual matches, with handles. Keyed by match_decisions.id because an offer id dies with the 24-hour cache. Returns no profile ids. Excludes any pair that has ever had a block, so a severed connection never returns (0029). 0037: also verified, course, level, music_skills, prompt_key and prompt_answer.';

revoke all on function public.my_connections() from public;
revoke all on function public.my_connections() from anon;
grant execute on function public.my_connections() to authenticated;

-- ---------------------------------------------------------------------------
-- 7. export_my_data(), replaced (0036 gave it its first body)
-- ---------------------------------------------------------------------------
create or replace function public.export_my_data()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid;
  v_cap constant integer := 5000;
  v_out jsonb;
begin
  v_me := (select auth.uid());

  if v_me is null or not public.is_member() then
    raise exception 'not_a_member' using errcode = 'P0031';
  end if;

  select jsonb_build_object(
    'about',
      'Your own data from Ohun. Other people appear only as a display name, for people you are connected with or have blocked, and never with an email, handle, photo or id. The pictures and audio files are not in this file.',
    'exported_at', now(),

    'profile', (
      select jsonb_build_object(
        'display_name', p.display_name,
        'display_name_chosen', p.display_name_set,
        'email', u.email,
        'joined_at', p.created_at,
        'whatsapp', p.whatsapp,
        'instagram', p.instagram,
        'terms_accepted_at', p.terms_accepted_at,
        'terms_version', p.terms_version,
        'age_confirmed_at', p.age_confirmed_at,
        'is_artist', exists (select 1 from public.artists a where a.id = p.id),
        'is_manager', p.is_manager,
        'is_admin', p.is_admin,
        -- 0037. The date the OAU check passed, and nothing about HOW: never the
        -- student email and never its hash, which are not in this function's reach.
        'oau_verified_at', p.oau_verified_at,
        'course', p.course,
        'level', p.level,
        'music_skills', to_jsonb(p.music_skills),
        'prompt_key', p.prompt_key,
        'prompt_answer', p.prompt_answer
      )
        from public.profiles p
        join auth.users u on u.id = p.id
       where p.id = v_me
    ),

    'taste', (
      select jsonb_build_object(
        'genres', to_jsonb(p.genres),
        'intents', to_jsonb(p.intents)
      )
        from public.profiles p
       where p.id = v_me
    ),

    'pinned_songs', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'position', s.position,
          'title', s.title,
          'artist', s.artist,
          'source', s.source,
          'source_id', s.source_id
        )
        order by s.position
      )
        from public.pinned_songs s
       where s.user_id = v_me
    ), '[]'::jsonb),

    'photos', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'slot', f.position,
          'visibility', f.visibility,
          'added_at', f.created_at
        )
        order by f.position
      )
        from public.profile_photos f
       where f.user_id = v_me
    ), '[]'::jsonb),

    'plays', jsonb_build_object(
      'total', (select count(*) from public.track_plays x where x.user_id = v_me),
      'included', (
        select count(*)
          from (
            select 1
              from public.track_plays x
             where x.user_id = v_me
             limit v_cap
          ) c
      ),
      'newest_first', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'track', t.title,
            'artist', a.artist_name,
            'played_at', r.played_at
          )
          order by r.played_at desc, r.id desc
        )
          from (
            select x.id, x.track_id, x.played_at
              from public.track_plays x
             where x.user_id = v_me
             order by x.played_at desc, x.id desc
             limit v_cap
          ) r
          join public.tracks t on t.id = r.track_id
          join public.artists a on a.id = t.artist_id
      ), '[]'::jsonb)
    ),

    'saves', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'track', t.title,
          'artist', a.artist_name,
          'saved_at', sv.created_at
        )
        order by sv.created_at desc
      )
        from public.saved_tracks sv
        join public.tracks t on t.id = sv.track_id
        join public.artists a on a.id = t.artist_id
       where sv.user_id = v_me
    ), '[]'::jsonb),

    'follows', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'artist', a.artist_name,
          'followed_at', fo.created_at
        )
        order by fo.created_at desc
      )
        from public.artist_follows fo
        join public.artists a on a.id = fo.artist_id
       where fo.user_id = v_me
    ), '[]'::jsonb),

    'ambient_taps', jsonb_build_object(
      'total', (select count(*) from public.ambient_taps x where x.user_id = v_me),
      'included', (
        select count(*)
          from (
            select 1
              from public.ambient_taps x
             where x.user_id = v_me
             limit v_cap
          ) c
      ),
      'newest_first', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'track', t.title,
            'artist', a.artist_name,
            'day', r.tap_day
          )
          order by r.created_at desc, r.id desc
        )
          from (
            select x.id, x.track_id, x.tap_day, x.created_at
              from public.ambient_taps x
             where x.user_id = v_me
             order by x.created_at desc, x.id desc
             limit v_cap
          ) r
          join public.tracks t on t.id = r.track_id
          join public.artists a on a.id = t.artist_id
      ), '[]'::jsonb)
    ),

    'app_events', jsonb_build_object(
      'total', (select count(*) from public.app_events x where x.user_id = v_me),
      'included', (
        select count(*)
          from (
            select 1
              from public.app_events x
             where x.user_id = v_me
             limit v_cap
          ) c
      ),
      'newest_first', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'name', r.name,
            'detail', r.detail,
            'day', r.event_day
          )
          order by r.created_at desc, r.id desc
        )
          from (
            select x.id, x.name, x.detail, x.event_day, x.created_at
              from public.app_events x
             where x.user_id = v_me
             order by x.created_at desc, x.id desc
             limit v_cap
          ) r
      ), '[]'::jsonb)
    ),

    -- What they decided, and when. NOT about whom.
    'decisions', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'decision', d.decision,
          'decided_at', d.created_at
        )
        order by d.created_at desc, d.id desc
      )
        from public.match_decisions d
       where d.viewer_id = v_me
    ), '[]'::jsonb),

    -- Mutual say-hi, as my_connections() decides it. A display name and a date.
    'connections', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'display_name',
            case when cp.display_name_set then cp.display_name else 'A member' end,
          'connected_at', greatest(mine.created_at, theirs.created_at)
        )
        order by greatest(mine.created_at, theirs.created_at) desc, mine.id desc
      )
        from public.match_decisions mine
        join public.match_decisions theirs
          on theirs.viewer_id = mine.candidate_id
         and theirs.candidate_id = mine.viewer_id
         and theirs.decision = 'hi'
        join public.profiles cp on cp.id = mine.candidate_id
       where mine.viewer_id = v_me
         and mine.decision = 'hi'
    ), '[]'::jsonb),

    -- Blocks they made, active and lifted. A display name and dates.
    'blocks', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'display_name',
            case when bp.display_name_set then bp.display_name else 'A member' end,
          'blocked_at', b.created_at,
          'lifted_at', b.unblocked_at
        )
        order by b.created_at desc, b.id desc
      )
        from public.blocks b
        join public.profiles bp on bp.id = b.blocked_id
       where b.blocker_id = v_me
    ), '[]'::jsonb),

    -- Reports they filed: the reason, and nothing about whom or what.
    'reports', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'about', rp.item_type,
          'reason', rp.reason,
          'filed_at', rp.created_at,
          'status', rp.status
        )
        order by rp.created_at desc, rp.id desc
      )
        from public.reports rp
       where rp.reporter_id = v_me
    ), '[]'::jsonb),

    -- Null when they are not an artist.
    'artist', (
      select jsonb_build_object(
        'artist_name', ar.artist_name,
        'since', ar.created_at,
        'tracks', coalesce((
          select jsonb_agg(
            jsonb_build_object(
              'title', t.title,
              'genre', t.genre,
              'status', t.status,
              'published_at', t.created_at
            )
            order by t.created_at, t.id
          )
            from public.tracks t
           where t.artist_id = ar.id
        ), '[]'::jsonb)
      )
        from public.artists ar
       where ar.id = v_me
    ),

    'artist_applications', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'artist_name', ap.artist_name,
          'status', ap.status,
          'applied_at', ap.created_at,
          'decided_at', ap.decided_at
        )
        order by ap.created_at desc, ap.id desc
      )
        from public.artist_applications ap
       where ap.user_id = v_me
    ), '[]'::jsonb)
  )
  into v_out;

  return v_out;
end;
$$;

comment on function public.export_my_data() is
  'Members only. The caller''s own rows as one JSON value. Other people appear only as a display name (connections, blocks), never an id, email, handle or photo; decisions carry no identity; reports carry the reason only. Takes no argument. 0037: the profile section also holds oau_verified_at, course, level, music_skills, prompt_key and prompt_answer, and never the student email or its hash.';

revoke all on function public.export_my_data() from public;
revoke all on function public.export_my_data() from anon;
grant execute on function public.export_my_data() to authenticated;

commit;
