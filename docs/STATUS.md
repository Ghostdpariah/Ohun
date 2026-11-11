# Status (as of 2026-11-11)

## Built and working (user-tested on localhost)
- M0 shell, tokens, theme toggle. M1 sign-up and sessions (invite codes, magic link, RLS, rate limits, /auth/confirm token-hash flow, proxy guards).
- M2 profile and taste (genres, intents, three pinned songs with iTunes search, display name step).
- M3a artists, direct-from-browser uploads (audio and covers), publish_track, feed from real data, signed-URL playback.
- M3b player (provider in shell, mini-player, Now Playing, seek, queue, saves, follows, play counts, genre filter, Media Session).
- M3c profile photos (private avatars bucket), public artist page, public follower count, artist_photo_path.
- Email works end to end: domain ohun.ng (Whogohost registrar, Cloudflare DNS), Resend domain mail.ohun.ng verified, Supabase custom SMTP on.

## Migrations
0001-0015 are APPLIED to the user's development Supabase project. 0016-0018 (referral links) are WRITTEN, REVISED, REVIEWED, and READY TO APPLY. Not yet applied.
0001 profiles/invites/is_member/RLS; 0002 redeem_invite; 0003 rate limit; 0004 default privileges; 0005 defer invites.used_by FK; 0006 profile taste + pinned_songs; 0007 display_name_set; 0008 pinned song source; 0009 artists/tracks/publish_track/remove_my_track; 0010 storage buckets; 0011 saved_tracks/artist_follows; 0012 track_plays/record_play/stats; 0013 avatars; 0014 artist_follower_count; 0015 artist_photo_path; 0016 referral_links, app_settings, slug helpers (slug_is_reserved, new_member_slug, new_artist_slug), triggers, backfill; 0017 lagos_day_start, referral_link_status, redeem_referral, accept_terms; 0018 counts, is_manager/is_admin, get_limits, manager functions, set_link_cap, update_limits, set_terms_version.
The directory holds exactly 0001-0018; the stray temporary copy of 0016 that an earlier handoff mentioned no longer exists.

### Applying 0017 or 0018 twice: the 42P13 risk
0001-0016 are safely re-runnable (create table / index / trigger if not exists, and create or replace on functions whose signature has never moved). 0017 and 0018 are NOT, because `create or replace function` cannot change a function's RETURN type: it raises 42P13 "cannot change return type of existing function". Adding a column to a `returns table (...)` list counts as changing it.

Six functions have had more than one return type across drafts. Against the current files:
- 0017 redeem_referral(text, boolean, boolean, text): was public.profiles, now timestamptz
- 0017 accept_terms(text, boolean): was public.profiles, now timestamptz
- 0018 create_campaign_link(text, text, integer): was public.referral_links, now table (7 columns)
- 0018 set_link_active(uuid, boolean): was public.referral_links, now table (7 columns)
- 0018 set_link_cap(uuid, integer): was public.referral_links, now table (7 columns)
- 0018 list_links(text): was table (8 columns), now table (9: updated_at added)

Why this matters: the failing statement aborts the migration PART WAY THROUGH. Everything above it in the file has already applied, so the database is left half-migrated, which is the worst outcome of the three.

Run this before applying 0017 or 0018 to any database you are not certain about. It only reads the catalog:

    select p.proname,
           pg_get_function_identity_arguments(p.oid) as args,
           pg_get_function_result(p.oid) as result
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('redeem_referral', 'accept_terms', 'create_campaign_link',
                         'set_link_active', 'set_link_cap', 'list_links')
     order by p.proname;

- ZERO rows: no draft has ever been applied here. Apply both files as they are.
- Rows whose `result` already matches the list above ("timestamp with time zone", "TABLE(...)"): apply as they are; create or replace is happy when the type is unchanged.
- Any row whose `result` is `profiles`, `referral_links`, or a TABLE with the wrong columns: add the matching `drop function if exists public.<name>(<args>);` at the TOP of that file, above the first create, then apply. The file re-grants execute immediately after each create, so a drop loses nothing.

Note that `drop function` matches on the argument list, so a draft carrying DIFFERENT arguments survives the drop and `create or replace` then adds an OVERLOAD instead of replacing. If the `args` column above does not match the signature in the file, drop that row's exact signature by hand first.

## Tests (supabase/tests)
01 redeem_invite, 02 race (needs dblink, not runnable in the SQL editor), 03 RLS and grants, 04 publishing (verified 12/12 ok), 05 saves/follows, 06 plays, 07 avatars, 08 artist_photo_path. The user did not paste every report for 05-08.
01 and 03 DO have the P0004 harness fix: both define a helper with `when assert_failure then` alongside `when others then`, and 01 carries the comment explaining why. An earlier handoff said otherwise; that was wrong.
01 and 03 now END WITH `rollback;`, so you paste `begin;` and then the file, and do not type the rollback yourself. Their header comments were updated to match: both previously claimed the file contained no transaction control of its own. 04-08 are unchanged -- they self-close by raising, which aborts the transaction. Neither 01 nor 03 has been re-run since the change.
09 and 10 (referrals) are NOT written yet.

## In progress: referral links, step 1 of 2
Migrations 0016-0018 are WRITTEN, revised, reviewed, and ready to apply. Not applied.

Revisions from the first review. 1-4 are now in the SQL; 5 and 6 are app and doc work still to do:
1. DONE. update_limits() propagates a changed member or artist default to the links of that kind whose max_joins still equals the old default; manager-only set_link_cap(link, n) added.
2. DONE. Reserved slugs (campus, oau, ohun, admin, official, team, support, help, join, terms, privacy, invite, api, app, www, plus artist): an artist link built from one always gets a random suffix, and create_campaign_link() refuses one outright.
3. DONE in SQL. accept_terms(version, age_confirmed) for existing members, whose consent columns are null. The one-time interstitial is app work.
4. DONE. random_slug, slugify and the three new slug helpers are revoked from public, anon and authenticated.
5. TODO (app). Cache referral_link_status 30 s per slug; rate-limit repeated misses per IP.
6. DONE. README "How sign-up works" now carries the caveat: redeem_invite never reads app_settings, so a code ignores max_members, max_joins_per_day and signups_open, and a code-joined member has no consent record and meets the terms interstitial.

Accepted in the 2026-11-11 pass, all now in the SQL:
A. get_limits(), manager-readable. app_settings had no grants and no getter, so /admin/links could not show the limits and the new-link form could not prefill the campaign default.
B. create_campaign_link() takes p_max_joins optionally and falls back to campaign_default_max_joins. That default was stored and unreachable.
C. The daily cap counts a half-open range on created_at via lagos_day_start(), not a cast to ::date, so profiles_created_at_idx is actually usable.
D. redeem_referral() and accept_terms() REJECT a terms version that is not app_settings.terms_version (P0030) instead of storing whatever arrives. The slug and consent flags travel through auth user_metadata, which anyone with the public anon key can write.
E. referral_links.updated_by and .updated_at, written by set_link_active, set_link_cap and create_campaign_link. Managers keep broad powers over any link; this is the accountability record instead of a scope rule. set_link_active, set_link_cap and create_campaign_link now return a narrowed seven-column row (no owner_id, no updated_by); list_links returns updated_at and never updated_by.

Other decisions made while revising, open to the reviewer's objection: accept_terms lives in 0017 with the other consent code; get_limits is manager-readable rather than admin-only; propagation touches member and artist links only, never campaign links or hand-set caps; set_terms_version(version) is admin-only and deliberately separate from update_limits, since bumping it re-prompts every member.

New error codes: P0030 terms_version_mismatch, P0031 not_a_member, P0032 invalid_terms_version, P0033 slug_reserved.

Then: tests 09 (join/caps) and 10 (admin/roles), then the app code (see docs/ROADMAP.md, steps 1 and 2).

## Known issues and gaps
- `npm run build` has never been run on the user's machine.
- redeem_invite still raises already_member with SQLSTATE P0004; any test must catch assert_failure explicitly.
- Terms and Privacy: a draft exists (the user will supply final text for content/terms.md and content/privacy.md after a lawyer reviews it). The consent boxes link to those pages.
- Profile badge copy still says "OAU verified": one occurrence, src/components/profile/identity-card.tsx:180, rendered next to <VerifiedBadge /> from src/components/profile/verified-badge.tsx (whose doc comment also uses the phrase). Change to "Invited member". There is no "Verified OAU student" string anywhere in src/, despite what an earlier handoff said.
- No "Invite friends" screen yet; each existing member has three old invite codes the app does not show.
