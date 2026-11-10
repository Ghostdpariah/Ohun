# Status (as of 2026-11-10)

## Built and working (user-tested on localhost)
- M0 shell, tokens, theme toggle. M1 sign-up and sessions (invite codes, magic link, RLS, rate limits, /auth/confirm token-hash flow, proxy guards).
- M2 profile and taste (genres, intents, three pinned songs with iTunes search, display name step).
- M3a artists, direct-from-browser uploads (audio and covers), publish_track, feed from real data, signed-URL playback.
- M3b player (provider in shell, mini-player, Now Playing, seek, queue, saves, follows, play counts, genre filter, Media Session).
- M3c profile photos (private avatars bucket), public artist page, public follower count, artist_photo_path.
- Email works end to end: domain ohun.ng (Whogohost registrar, Cloudflare DNS), Resend domain mail.ohun.ng verified, Supabase custom SMTP on.

## Migrations
0001-0015 are APPLIED to the user's development Supabase project. 0016-0018 (referral links) are WRITTEN and REVIEWED but NOT applied.
0001 profiles/invites/is_member/RLS; 0002 redeem_invite; 0003 rate limit; 0004 default privileges; 0005 defer invites.used_by FK; 0006 profile taste + pinned_songs; 0007 display_name_set; 0008 pinned song source; 0009 artists/tracks/publish_track/remove_my_track; 0010 storage buckets; 0011 saved_tracks/artist_follows; 0012 track_plays/record_play/stats; 0013 avatars; 0014 artist_follower_count; 0015 artist_photo_path; 0016 referral_links, app_settings, triggers, backfill; 0017 referral_link_status, redeem_referral; 0018 counts, manager functions, update_limits.
There is a stray file supabase/migrations/0016_referral_links.sqlxRsqC4 (temporary copy; differs only by error code P0030 vs P0025). Ask which is intended, delete the stray.

## Tests (supabase/tests)
01 redeem_invite, 02 race (needs dblink, not runnable in the SQL editor), 03 RLS and grants, 04 publishing (verified 12/12 ok), 05 saves/follows, 06 plays, 07 avatars, 08 artist_photo_path. The user did not paste every report for 05-08. 01 and 03 predate the P0004 harness fix and may still trip on it (see docs/SECURITY.md). 09 and 10 (referrals) are NOT written yet.

## In progress: referral links, step 1 of 2
Migrations 0016-0018 passed review with these REQUIRED revisions, not yet made:
1. update_limits() must also propagate new defaults to existing links of that kind whose max_joins still equals the old default; add manager-only set_link_cap(link, n).
2. Reserved slugs (campus, oau, ohun, admin, official, team, support, help, join, terms, privacy, invite, api, app, www): artist links built from these always get a random suffix.
3. accept_terms(version, age_confirmed) for existing members (consent columns are null for them) plus a one-time interstitial in the app.
4. revoke execute on random_slug and slugify from public, anon, authenticated.
5. App: cache referral_link_status 30 s per slug; rate-limit repeated misses per IP.
6. README: invite codes bypass member and daily caps.
Then: tests 09 (join/caps) and 10 (admin/roles), then the app code (see docs/ROADMAP.md, steps 1 and 2).

## Known issues and gaps
- `npm run build` has never been run on the user's machine.
- redeem_invite still raises already_member with SQLSTATE P0004; any test must catch assert_failure explicitly.
- Terms and Privacy: a draft exists (the user will supply final text for content/terms.md and content/privacy.md after a lawyer reviews it). The consent boxes link to those pages.
- Profile badge copy still says "OAU verified" / "Verified OAU student": change to "Invited member".
- No "Invite friends" screen yet; each existing member has three old invite codes the app does not show.
