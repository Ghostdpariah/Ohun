# Decisions and why

## Product
- Music is the identity and the hook; dating is one intent among several ("friends", "jam partners", "events", "open to something more"). "Open to something more" is visible to a person only if they chose it too.
- Retention hooks (unproven; measure in the beta): artists checking their numbers, a weekly campus chart, fresh drops. Not intents.
- Launch is OAU only (testing ground; scale-out undecided). The name must not contain OAU. "OAU" appears only as a plain-text pill. Never use official OAU crests or logos.
- Audio: campus artists upload their own tracks (max 5 published, 10 MB, mp3/m4a). Mainstream songs are metadata only (title/artist via the iTunes search from the browser; no Apple artwork or previews stored). No general streaming catalog. No in-app chat (a WhatsApp/Instagram handoff after mutual consent). No video, no feed posts. Other creatives and news come after the beta.
- Cost control: audio egress is the main cost driver; the queue stops at the end of the list (no endless wrap).

## Access (replaces per-person invite codes)
- Referral links for everyone. Kinds: member (auto, random slug, cap 25), artist (auto, readable slug, cap 150), campaign (manager creates, default cap 500). Campus caps: 600 members, 150 joins per day (Africa/Lagos day). All changeable in the app by an admin; the caps are folded into a single "full" state so the join page never reveals headcount.
- Consent is captured on the join page (18+ checkbox, Terms and Privacy checkbox) and stored with a version and date. Existing members must accept through an interstitial.
- Inviters see COUNTS only ("N joined", "M active"); never who. "Active" = joined through the link and played at least one track within 7 days of joining. Rankings use active joins, not raw joins.
- Roles: member; artist (a row in artists); manager (profiles.is_manager: campaign links, artist approvals); admin (profiles.is_admin: everything, can promote managers). Neither flag is ever client-writable.
- Artists apply in the app (name + rights confirmation); a manager approves. This is the copyright and moderation gate. SQL promotion stays only as an emergency fallback.
- Old invite codes and redeem_invite stay as an admin fallback.

## Privacy and safety
- Profile photos: private bucket, 512px WebP, 300-second signed URLs minted on the server. Visible to the owner, and to every member on an artist's public page (artists consent when approved). Matches will see them later via can_view_avatar() (the single place to extend; M5 must make blocked pairs return false before any match branch).
- Display names derived from an email are never shown (display_name_set); artist pages use artist_name.
- Photos and tracks: removal through status/clear functions; takedown is manual for the beta.

## Matching (M4, not built; defaults proposed)
Weekly batch (Friday evening, Africa/Lagos), about 5 matches per person per week, score = shared followed artists + pinned songs + genres + a small bonus for aligned intent. "Say hi" is a request the other person must accept; handles (optional WhatsApp number, Instagram) appear only after both accept. Show per-card reason ("You both follow X"). No swiping.

## Infrastructure and money
Dev Supabase project is separate from production. Production needs Supabase Pro (free tier has 5 GB egress and pauses), Vercel Pro (Hobby is non-commercial), Resend (free is 100 emails/day; Pro for the launch month). Domain ohun.ng is registered at Whogohost with DNS on Cloudflare.
