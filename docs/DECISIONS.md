# Decisions and why

## Product
- Music is the identity and the hook; dating is one intent among several. The five, fixed by profiles_intents_known in 0021: "friends", "jam partners", "events", "network", "meet someone". "Meet someone" is visible to a person only if they chose it too; the other four are shown freely. It replaced "open to something more" (0006), which was deleted from existing rows rather than renamed — a vague openness and naming what you want are different statements, and carrying the old pick across would have answered that question on somebody's behalf. Anyone affected is asked again by the intents gate.
- At most 4 of the 5 intents (profiles_intents_max, deliberately left at 4 by 0021). Nobody can pick everything, so a filled column always carries a preference rather than a shrug — which is the only reason the column is worth matching on.
- Retention hooks (unproven; measure in the beta): artists checking their numbers, a weekly campus chart, fresh drops. Not intents.
- Launch is OAU only (testing ground; scale-out undecided). The name must not contain OAU. "OAU" appears only as a plain-text pill. Never use official OAU crests or logos.
- Audio: campus artists upload their own tracks (10 MB, mp3/m4a; the max of 5 published was dropped in 0026). Mainstream songs are metadata only (title/artist via the iTunes search from the browser; no Apple artwork or previews stored). No general streaming catalog. No in-app chat (a WhatsApp/Instagram handoff after mutual consent). No video, no feed posts. Other creatives and news come after the beta.
- Cost control: audio egress is the main cost driver; the queue stops at the end of the list (no endless wrap).

## Access (replaces per-person invite codes)
- Referral links for everyone. Kinds: member (auto, random slug, cap 25), artist (auto, readable slug, cap 150), campaign (manager creates, default cap 500). Campus caps: 600 members, 150 joins per day (Africa/Lagos day). All changeable in the app by an admin; the caps are folded into a single "full" state so the join page never reveals headcount.
- Consent is captured on the join page (18+ checkbox, Terms and Privacy checkbox) and stored with a version and date. Existing members must accept through an interstitial.
- Inviters see COUNTS only ("N joined", "M active"); never who. "Active" = joined through the link and played at least one track within 7 days of joining. Rankings use active joins, not raw joins.
- Roles: member; artist (a row in artists); manager (profiles.is_manager: campaign links, artist approvals); admin (profiles.is_admin: everything, can promote managers). Neither flag is ever client-writable.
- Artists apply in the app (name + rights confirmation); a manager approves. This is the copyright and moderation gate. SQL promotion stays only as an emergency fallback.
- Old invite codes and redeem_invite stay as an admin fallback.

## Privacy and safety
- Profile photos: private bucket, 512px WebP, 300-second signed URLs minted on the server. SIX SLOTS per person since 0022, each with its own visibility — everyone, matches or hidden — and each slot's setting shown inline under it, never behind a menu.
- Photo visibility defaults to "everyone" for a NEW photo (0022), which is a widening: before this, a non-artist's photo was visible to nobody but themselves and an artist's to every member regardless of the setting. The inline control is what makes that defensible — the default is open, but it is always on screen and one tap from changing. The 0023 backfill copies each existing photo's old value across as-is, so nothing anybody already uploaded widened because the default changed.
- No owner is special-cased. An artist may restrict their own slot 1; artist_photo_path() then returns null and the artist page shows their initial. A rule forbidding that was written and dropped: it stopped one of four ways to end up with no picture, so it bought a speed bump and no guarantee, at the price of a control that could refuse.
- can_view_photo() is the single place to extend (it replaced can_view_avatar() for the new table): matches land there, and M5 must make blocked pairs return false before any match branch.
- Display names derived from an email are never shown (display_name_set); artist pages use artist_name.
- Photos and tracks: removal through status/clear functions; takedown is manual for the beta.

## Matching (M4, FROZEN 2026-11-13; not built)
On demand, not a weekly batch. A member opens /matches and their stack is computed then, cached for 24 hours. The cache is what makes "on demand" affordable: the scoring query runs once per person per day instead of once per screen open, and the stack a person half-worked-through is still the same stack when they come back that evening. It replaces the Friday-evening batch of about 5, which tied a person's whole week to one moment they might not open the app for.

Top 50, ranked by score: shared followed artists + pinned songs + genres + a small bonus for aligned intent. Fifty is a cap on decision fatigue, not a limit of the data — going past it is an infinite scroll and a code change, parked in POST_BETA with a four-week review trigger.

SWIPE is the primary interaction, with tap buttons as equal alternatives — not a fallback. This reverses the earlier "No swiping". The buttons are what keep the screen usable without a trackpad gesture and reachable at the 44px minimum, so they are built at the same time rather than added after.

A pass is SILENT. The other person is never told they were passed over, in any form: no count, no "someone looked", nothing. It is the one place where saying less is the whole feature.

"Say hi" stays a request the other person must accept. Handles — a WhatsApp number and an Instagram handle, both optional to fill in — appear only after BOTH have accepted. Nothing in the app shows a handle before that, which is also why there is no in-app chat for the beta.

A photo is required to be in the stack. Matching on taste and then showing a blank card wastes both people's attention, and six slots with per-slot visibility (0022) means the requirement is one photo, not an open profile. can_view_photo() is the single gate: match-visible photos land there, and M5's blocked pairs must return false before any match branch.

NO verified badge, and nothing in M4 implies one. Hard rule 6 holds here exactly as everywhere else: there is no check behind it, and a badge that means nothing is worse than no badge. The real thing is in POST_BETA as a must-have by scale, behind actual pose-matching and a dispute path.

Per-card reason, as before ("You both follow X").

## Pending decisions
Open questions that are deliberately not settled. Each one names what it blocks and when it has to be answered.

**Ambient music during matches.** A campus track plays automatically at the top of the matches screen while the user swipes; not gated, not forced; rotates every 3-5 cards. Taps on the player pin or follow; silence from the user is just silence. Delivers artist exposure as a byproduct of the match flow without the signal-corruption cost of a gate. Monetization vector: artists pay for priority rotation in the pool. STATUS: deliberately held open pending cofounder discussion. M4 ships with UI provision (vertical space above the card stack for a player band) so adding this is a drop-in rather than a rebuild. Must be decided before beta launch.

## Infrastructure and money
Dev Supabase project is separate from production. Production needs Supabase Pro (free tier has 5 GB egress and pauses), Vercel Pro (Hobby is non-commercial), Resend (free is 100 emails/day; Pro for the launch month). Domain ohun.ng is registered at Whogohost with DNS on Cloudflare.
