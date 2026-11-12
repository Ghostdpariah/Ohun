-- M2 taste, revised: five intents, and 'open_to_more' is gone.
--
-- 0006 fixed the vocabulary at four: friends, jam_partners, events,
-- open_to_more. This replaces the last one with two narrower choices,
-- 'network' and 'meet_someone', so the list becomes:
--
--   friends, jam_partners, events, network, meet_someone
--
-- 'open_to_more' is DELETED from existing rows, not renamed to
-- 'meet_someone'. Those are not the same statement: one is a vague openness,
-- the other names what the person wants. Carrying the old pick across would be
-- answering a question on somebody's behalf that they were never asked, and on
-- the one topic where that matters most. The new intents gate in src/proxy.ts
-- asks them again instead.
--
-- profiles_intents_max STAYS AT 4 on purpose. Five options and a ceiling of
-- four means nobody can pick everything, so the column always carries a
-- preference rather than a shrug. That is a product decision, not an
-- oversight: see the note at the bottom about what it costs.

-- ---------------------------------------------------------------------------
-- One transaction, deliberately, and the only migration in this repo that
-- takes one.
--
-- The shape here is drop -> update -> add, which is exactly the shape that
-- leaves a half-migrated table: if the add failed, public.profiles would be
-- left with NO allowlist on intents at all, and nothing would stop the next
-- write putting anything in it. docs/STATUS.md calls a half-applied migration
-- the worst of the three outcomes, and this makes it unreachable.
--
-- If you paste this and it errors, you are left inside an open transaction.
-- Run `rollback;` before anything else.
-- ---------------------------------------------------------------------------
begin;

-- Dropped first so this file is re-runnable. A second run drops whichever
-- version of the constraint is there, finds no rows left to clean, and adds
-- the same constraint back.
alter table public.profiles
  drop constraint if exists profiles_intents_known;

update public.profiles
   set intents = array_remove(intents, 'open_to_more')
 where 'open_to_more' = any(intents);

-- This add cannot fail on existing data, and the reason is worth stating
-- rather than hoping: profiles_intents_known has been in force since 0006, so
-- every row's intents are a subset of {friends, jam_partners, events,
-- open_to_more}. The update above removes the only one of those four that is
-- not in the new list, so what remains is a subset of {friends, jam_partners,
-- events}, which is a subset of the allowlist below.
--
-- array_remove removes every occurrence and keeps the array one-dimensional.
-- A row left with nothing becomes '{}', which profiles_intents_max already
-- allows: its array_ndims branch exists for exactly that case.
alter table public.profiles
  add constraint profiles_intents_known
  check (
    intents <@ array[
      'friends', 'jam_partners', 'events', 'network', 'meet_someone'
    ]::text[]
  );

comment on column public.profiles.intents is
  'What the member is here for. Closed vocabulary (profiles_intents_known), at most 4 of the 5 (profiles_intents_max), so a filled column always carries a preference rather than everything. The app list in src/lib/profile/constants.ts mirrors this, not the other way round.';

commit;

-- ---------------------------------------------------------------------------
-- What this costs, so it is not a surprise later
--
-- 1. Anyone whose only intent was 'open_to_more' now has an empty array. The
--    intents gate will hold them on the taste screen until they choose again,
--    which is the point.
--
-- 2. profiles_intents_max is 4 and there are now 5 chips, so selecting a fifth
--    raises 23514. toggleIntent() already maps that to the 'not_allowed'
--    message, which is generic. The app landing changes that copy to say the
--    limit out loud, because "not allowed" is not an answer to "why did my tap
--    do nothing".
--
-- 3. Two documents now describe a product that no longer exists:
--    docs/DECISIONS.md records 'open to something more' as one of the four
--    intents AND the rule that it is visible to a person only if the other
--    person chose it too, and design/README.md repeats that rule. The
--    design/screens/profile-*.html mockups still draw the chip with a padlock.
--    Whether that mutual-visibility rule now applies to 'meet_someone' is a
--    product question this migration does not answer and M4 matching will have
--    to.
-- ---------------------------------------------------------------------------
