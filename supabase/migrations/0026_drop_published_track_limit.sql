-- Remove the per-artist published-track cap.
--
-- ---------------------------------------------------------------------------
-- WHAT THE CAP ACTUALLY WAS
--
-- Not a count inside publish_track(). 0009 deliberately put the rule on the
-- TABLE instead: a BEFORE INSERT OR UPDATE OF status trigger
-- (tracks_published_limit_trg) running enforce_published_track_limit(), with
-- `published_count >= 5` hardcoded and raising track_limit_reached / P0005.
--
-- That choice is why this migration is two statements rather than a function
-- rewrite, and it is also why dropping the trigger removes the rule from
-- EVERY write path at once — publish_track(), a direct insert, an admin insert
-- in the SQL editor, a reinstatement that flips status back to 'published'.
-- There is no second place to check.
-- ---------------------------------------------------------------------------
--
-- Order is not optional: the trigger depends on the function, so dropping the
-- function first fails with 2BP01. Dropped explicitly and never with CASCADE,
-- so nothing else can disappear quietly.
--
-- Wrapped in begin/commit so a partial run is impossible. The half state is
-- harmless rather than dangerous — a function with no trigger attached
-- enforces nothing — but there is no reason to leave an orphan SECURITY
-- DEFINER function behind on a failed run.
--
-- ---------------------------------------------------------------------------
-- WHAT IS NOT TOUCHED
--
-- The two other limit triggers in 0011 are different rules on different
-- tables and both stay: saved_tracks_limit_trg (500 saves, via
-- enforce_saved_track_limit) and artist_follows_limit_trg (200 follows, via
-- enforce_follow_limit).
--
-- The per-file size limit stays too, in all three of its places: the
-- tracks_size_bytes check in 0009, the audio bucket's own file size limit in
-- 0010, and publish_track()'s metadata read. 10 MB a track is now the only
-- ceiling an artist meets.
-- ---------------------------------------------------------------------------
--
-- No new error codes. P0005 (track_limit_reached) becomes unraisable and is
-- RETIRED, not freed for reuse — the same treatment P0010 and P0037 get in
-- docs/SECURITY.md, so an old client's error-code map can never collide with a
-- new meaning. Codes in use still run to P0045. Never P0004.

begin;

drop trigger if exists tracks_published_limit_trg on public.tracks;

drop function if exists public.enforce_published_track_limit();

commit;
