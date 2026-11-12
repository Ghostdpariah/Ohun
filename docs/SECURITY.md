# Security rules and lessons

## Database
- RLS on every table. Revoke all from anon, authenticated, public first, then grant explicitly. Column-level grants only (INSERT/UPDATE name the columns). Never grant is_admin, is_manager, invited_by, id, status, audio_path, size_bytes, photo_path.
- Never RETURN a person's id from a function either, not just never grant the column. referral_links.owner_id and .updated_by are both ids: the manager functions read the full row internally and return a narrowed one, and list_links returns neither. A function that returns `table_name%rowtype` hands back every column the table ever gains, so prefer an explicit column list for anything a client calls.
- Every SECURITY DEFINER function: `set search_path = ''`, fully qualified names, `revoke all ... from public` and from anon, then grant only what is needed. Client-callable functions derive the caller from auth.uid(); never accept a user id from the client for ownership.
- Policies gate on public.is_member() then ownership. Ownership-by-folder for storage: (storage.foldername(name))[1] = auth.uid()::text; guard uuid casts so malformed names read as "no".
- Counts only: no function returns who joined, who follows, or who played.
- Error codes: never use SQLSTATE P0004 (ASSERT_FAILURE is not caught by `exception when others`). Legacy use is wider than it looks: redeem_invite (already_member) in 0002, and SEVEN raises in 0009 (path_outside_artist_folder x3, bad_audio_path, bad_cover_path x2, cover_pair_incomplete). Both are applied and tested; do not copy either, and any test touching 0009 must catch assert_failure explicitly. Codes in use run up to P0034 (P0030 terms_version_mismatch, P0031 not_a_member, P0032 invalid_terms_version, P0033 slug_reserved, P0034 settings_missing); P0010 is unused and stays that way. Continue upward from P0034.
- A closed list in SQL is usually closed in more than one place. check_rate_limit's bucket was restricted BOTH by a guard inside the function (0003:57, raising 22023) and by a CHECK constraint on signup_attempts.bucket (0003:17, raising 23514). Widening one without the other just moves the failure from the raise to the insert, and the app surfaces both as the same unhelpful message. 0020 widened both. Before adding a value to any enumerated column, grep for every place the old set appears.
- Path columns carry shape check constraints that force the first segment to equal the owner id.
- Storage MIME types are declared by the client; size is measured. Always send explicit contentType. Never trust file.type.
- The anon key is public: anyone can call the Auth API directly, so route guards are not the boundary. Every policy from M2 on requires is_member().

## App
- No service_role key. Server client uses the user's session.
- No audio_path or photo_path in client components; mint signed URLs on the server (audio 3600 s, avatars 300 s).
- Never show free text from a URL (use fixed error codes). Reject open redirects (no backslash, no //, same origin only).
- Rendering untrusted or authored text: never build an HTML string you then set via dangerouslySetInnerHTML. Prefer a parser that emits a typed tree and render it through JSX children, which React escapes on the way to the DOM — that makes the whole class of injection unreachable instead of mitigated, because a text run can only become a text node. If forced to a string-emitting library, escape first, before the transform, and do not trust the library to have done it. src/lib/content/markdown.ts is the worked example. The same rule is why artist_name is only ever a JSX text child: 0009 checks it for control characters and length, never for markup.
- Link destinations from authored content are gated to a same-site path, an https URL, or mailto. Protocol-relative `//host` is refused (it is another origin wearing a path's clothing), plain http is refused on consent-flow pages, and a refused destination renders its label as plain text rather than disappearing. Do not rely on React's own href sanitising: it has warned rather than blocked in some versions.
- current_terms_version() (0019) is granted to authenticated and REVOKED from anon, so /terms and /privacy — which are public, because somebody has to read them before they have an account — cannot show the version in force and deliberately do not. The string itself is not secret: referral_link_status() already returns terms_version to anon. The asymmetry is inconsistent rather than dangerous; putting the version on those pages needs a grant to anon, not a workaround.
- The terms gate covers /api/play/[id] like every other non-public route, BY DESIGN. A member whose consent has lapsed — because an admin called set_terms_version() — stops receiving audio until they re-consent, so a track playing at that moment stops at the next request. Consent lapsed means stop serving; a route that kept streaming because stopping felt rude would be the gate failing open on the one surface that costs real money. If it is ever exempted, that is a product decision to write down here, not a quiet one-line change in the proxy.
- The gate fails CLOSED when current_terms_version() raises (P0034): the proxy rewrites to /unavailable rather than letting the request through. The profiles fail-open two blocks above it is not a precedent — a failed row read is ordinary and every page re-reads, while an unreachable app_settings singleton means the database is not what the code thinks it is, and serving the app to somebody whose consent cannot be verified is the one thing the gate exists to prevent.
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
