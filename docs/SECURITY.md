# Security rules and lessons

## Database
- RLS on every table. Revoke all from anon, authenticated, public first, then grant explicitly. Column-level grants only (INSERT/UPDATE name the columns). Never grant is_admin, is_manager, invited_by, id, status, audio_path, size_bytes, photo_path.
- Never RETURN a person's id from a function either, not just never grant the column. referral_links.owner_id and .updated_by are both ids: the manager functions read the full row internally and return a narrowed one, and list_links returns neither. A function that returns `table_name%rowtype` hands back every column the table ever gains, so prefer an explicit column list for anything a client calls.
- Every SECURITY DEFINER function: `set search_path = ''`, fully qualified names, `revoke all ... from public` and from anon, then grant only what is needed. Client-callable functions derive the caller from auth.uid(); never accept a user id from the client for ownership.
- Policies gate on public.is_member() then ownership. Ownership-by-folder for storage: (storage.foldername(name))[1] = auth.uid()::text; guard uuid casts so malformed names read as "no".
- Counts only: no function returns who joined, who follows, or who played.
- Error codes: never use SQLSTATE P0004 (ASSERT_FAILURE is not caught by `exception when others`). Legacy use is wider than it looks: redeem_invite (already_member) in 0002, and SEVEN raises in 0009 (path_outside_artist_folder x3, bad_audio_path, bad_cover_path x2, cover_pair_incomplete). Both are applied and tested; do not copy either, and any test touching 0009 must catch assert_failure explicitly. Codes in use run up to P0033 (P0030 terms_version_mismatch, P0031 not_a_member, P0032 invalid_terms_version, P0033 slug_reserved); P0010 is unused and stays that way. Continue upward from P0033.
- Path columns carry shape check constraints that force the first segment to equal the owner id.
- Storage MIME types are declared by the client; size is measured. Always send explicit contentType. Never trust file.type.
- The anon key is public: anyone can call the Auth API directly, so route guards are not the boundary. Every policy from M2 on requires is_member().

## App
- No service_role key. Server client uses the user's session.
- No audio_path or photo_path in client components; mint signed URLs on the server (audio 3600 s, avatars 300 s).
- Never show free text from a URL (use fixed error codes). Reject open redirects (no backslash, no //, same origin only).
- Never reveal list membership or link existence beyond the join status contract. Same message whether or not something exists.
- Rate limits keep only HMAC digests (RATE_LIMIT_PEPPER); never log emails, invite codes or slugs.
- Validate everything on the server; the browser is not trusted.

## Lessons from real bugs (do not repeat)
1. Code asked for a column no migration created (display_name_set): endless redirect. Always list used columns and their migrations.
2. A FK on invites.used_by broke the claim-then-create pattern: made deferrable (0005).
3. Tests passed for the wrong reason or aborted because the caller was not who the comment said, or a direct insert ran as a role with no INSERT grant (42501 before the constraint). Always record and assert the caller; run owner-level fixtures after `reset role`.
4. Test ids must be valid hex UUIDs.
5. A server-only module reached the browser bundle through a shared import (next/headers error).
6. Browser audio: preload="none" means a retry must call play(); iOS needs play() inside the tap handler; never set src in an effect that also depends on play state.
7. A policy cannot make profiles readable to others without exposing every column: use narrow SECURITY DEFINER functions (artist_photo_path, artist_follower_count).
