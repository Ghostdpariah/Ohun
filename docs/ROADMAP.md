# Roadmap

## 1. Referral links (before any outside user)
Step 1 (revisions in STATUS.md, then tests 09/10, then app): /join/[slug] with the two consent boxes; server action (IP limit 60/h, email limit 5/h, then signInWithOtp with metadata referral_slug, age_confirmed, terms_version); auth callback calls redeem_referral (keep the invite-code path); /signup without a slug = Sign in plus "ask a friend for their link", invite-code form behind a disclosure; /invite (Invite friends: member link, Copy, Share on WhatsApp via wa.me, joined/active counts); artist page Share button (artist_share_slug) and "Invite your fans" card in "Your studio" (my_artist_link); /admin/links for managers (list_links, create_campaign_link, set_link_active, set_link_cap; admins: update_limits); /terms and /privacy render content/terms.md and content/privacy.md under a "Draft" banner; badge copy "Invited member"; the terms interstitial.
Step 2: artist_applications table, apply_to_be_artist, my_artist_application, manager list/decide functions (a manager cannot approve their own request unless admin; approve inserts into artists so the artist-link trigger runs), admin set_manager(email, enabled) and list_managers; pages /become-artist, /admin/artist-requests, /admin/team; Settings entries per role.
Designs: design/screens/join-*, invite-friends-*, become-artist-*, artist-requests-*, invite-links-* (no design for /admin/team: reuse the card list).

## 2. M4 matching (see DECISIONS.md for defaults)
Confirm with the user before building: where handles are entered (optional WhatsApp number and Instagram, private), match timing and count. Needs: match tables and weekly batch function, request/accept flow, consent-gated handle reveal, extend can_view_avatar for matched pairs, show names only when display_name_set, the matches screen states (new / request sent / both agreed).

## 3. M5 block and report
Block/report sheet (design/screens/report-block-*), admin review queue, "blocked people" in Settings, blocked pairs must return false in can_view_avatar and matching, a takedown process for tracks and photos, the artist-page "more options" button appears here (omitted until now).

## 4. M6 chart and analytics
Weekly chart ranked by DISTINCT listeners excluding the artist's own plays; events needed to measure retention (signup, play, follow, save, match opened, chat tapped, day-N return); 12-month retention rule for track_plays.

## 5. Before the beta (non-code, track with the user)
Production Supabase (Pro) and Vercel Pro deploy; production Site URL and redirect URLs; both Supabase email templates changed to the token-hash link (/auth/confirm?token_hash=...&type=email); CAPTCHA; real Terms/Privacy reviewed by a Nigerian lawyer; takedown process; phone tests including an iPhone; cleanup of orphaned storage uploads and a cap on unpublished uploads; npm run build on the user's machine; schedule cleanup_rate_limit_rows; the founder agreement and artist terms; written artist commitments and student interviews.
