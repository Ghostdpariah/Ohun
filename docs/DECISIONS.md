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

## Matching (M4, FROZEN 2026-11-13; SQL built in 0027, app not started)
On demand, not a weekly batch. A member opens /matches and their stack is computed then, cached for 24 hours. The cache is what makes "on demand" affordable: the scoring query runs once per person per day instead of once per screen open, and the stack a person half-worked-through is still the same stack when they come back that evening. It replaces the Friday-evening batch of about 5, which tied a person's whole week to one moment they might not open the app for.

Top 50, ranked by a WEIGHTED score: a shared pinned song is worth 4, a shared followed artist 3, a shared genre 1, and aligned intent a flat 1 however many intents align. The weights follow how rare each signal is. Three pinned slots each makes a song overlap close to deliberate; nothing caps how many artists somebody follows, so an artist is specific but cheaper; seven broad genre buckets with up to seven picks each means two people with nothing in common still share one or two by chance. Weighting them equally let that coincidence outrank real affinity. Intent is capped at one point because it is a tiebreaker, not a signal — a bigger bonus, and a mutual meet_someone is the one that would earn it, would let dating intent outrank music, which is the opposite of what this app is. The THRESHOLD is unweighted and separate: any one shared artist, song or genre admits a candidate, and the weights only decide the order. Fifty is a cap on decision fatigue, not a limit of the data — going past it is an infinite scroll and a code change, parked in POST_BETA with a four-week review trigger.

SWIPE is the primary interaction, with tap buttons as equal alternatives — not a fallback. This reverses the earlier "No swiping". The buttons are what keep the screen usable without a trackpad gesture and reachable at the 44px minimum, so they are built at the same time rather than added after.

A pass is SILENT. The other person is never told they were passed over, in any form: no count, no "someone looked", nothing. It is the one place where saying less is the whole feature.

"Say hi" stays a request the other person must accept. Handles — a WhatsApp number and an Instagram handle, both optional to fill in — appear only after BOTH have accepted. Nothing in the app shows a handle before that, which is also why there is no in-app chat for the beta.

A photo is required BOTH to appear in anyone's stack and to browse your own. Reciprocity: a member looking through other people's faces while showing none is the asymmetry the requirement exists to prevent, and tying browsing to it is also what gets profiles finished. Six slots with per-slot visibility (0022) means the requirement is one photo set to "everyone" — the visibility a stranger can actually see — not an open profile. can_view_photo() is the single gate: it gains the mutual-connection branch for photos marked "matches", and M5's blocked pairs must return false before any match branch.

A pass is FINAL, and so is a say-hi. Neither can be taken back: match_decisions is insert-only with no client grants, so there is no UPDATE privilege to revoke rather than a rule somebody could later relax. Cutting somebody off after a connection is M5's block, not an undo here.

Somebody who passed YOU stays in your stack, and you can say hi to them. Hiding them would leak their pass, which is the one thing the silent pass exists to prevent. The hi is wasted and the sender is never told so — invisible in both directions.

The stack SHRINKS as you decide and does not top up. Topping up is a slot machine. When it empties, the honest state is "No matches right now, come back tomorrow", which is also true: the next computation is a day away.

Reason text is MUSIC ONLY — a shared artist, a shared pinned song, a shared genre. Never an intent. The intent bonus still tunes the ranking, but surfacing it would break the mutual-visibility rule for meet_someone (above): a card reading "you both want to meet someone" tells the viewer what the other person picked whether or not they picked it too. The consequence is a threshold change: a candidate qualifies on at least one shared ARTIST, GENRE or SONG. Intent overlap alone never puts somebody in the stack, because a card that qualified on intent alone would have an empty reason block.

Two tables, not one, and the split is load-bearing. match_offers is the disposable 24-hour cache — ranks 1 to 50, deleted wholesale per viewer and rebuilt. match_decisions is permanent and insert-only. Putting the decision on the cached row would make the 24-hour delete forget who was passed, so a pass would last until midnight and the shrink would reset every morning; keeping the rows instead and updating them in place would mean the cache could never be cleanly rebuilt and the 50-row cap would be meaningless. Neither table has any client grant: the functions are the only way in, the same arrangement profile_photos uses.

A match card's signed photo URL contains the candidate's profile uuid, because profile_photos.path is generated from it (0022). Accepted for the beta — the uuid is inert without a function that takes one — and the correlation it allows, plus the /api/match-photo proxy that would close it, are written up in docs/SECURITY.md and docs/POST_BETA.md.

NO verified badge, and nothing in M4 implies one. Hard rule 6 holds here exactly as everywhere else: there is no check behind it, and a badge that means nothing is worse than no badge. The real thing is in POST_BETA as a must-have by scale, behind actual pose-matching and a dispute path.

Per-card reason, as before ("You both follow X").

AMBIENT MUSIC, DECIDED 2026-11-14. A campus track plays automatically in a band at the top of the matches screen while the member swipes. Not gated, not forced: it rotates every 3 to 5 cards, tapping the player pins the track or follows its artist, and silence from the member is just silence. It delivers artist exposure as a byproduct of the match flow, without the signal-corruption cost of a gate. Three consequences follow:

1. Ambient plays must be distinguishable from deliberate ones, and must not count toward the chart, artist listener counts, or any matching signal. The likely mechanism is a source column on track_plays, in a future migration (0028) written when the feature is built. It is not optional, because nothing today can tell the two apart: record_play(p_track_id) takes no source, and the client reports a play after 30 seconds of playback, which an auto-playing band reaches without the member doing anything. Two existing readers of track_plays would count it — my_track_stats() (an artist's own play counts) and the "active" definition in 0018 (at least one track_plays row in the first seven days), which feeds the referral counts and the ranking of links. Nothing in 0027 reads track_plays, so the matching signal is unaffected today.
2. Paid priority rotation — artists paying to be played more often in the pool — is a future monetization item, not beta scope. Nothing for it is built: no column, no function, no screen.
3. Ambient ships as part of the M4 app work. The matches screen is built with the player band in place, not with an empty gap left for it.

DESIGN CONSTRAINT on "plays automatically" — a constraint to design around, NOT a tested fact. Browsers, iOS Safari especially, may refuse play() when it is not called from inside a tap handler, and arriving at /matches by tapping a nav item may not count as one. So the band ATTEMPTS to play and, if the browser refuses, falls back to a visible "tap to play" state rather than sitting silent and looking broken. Audio the member has already unlocked with an earlier tap in the same session plays through. It is the same family as docs/SECURITY.md lesson 6, which found the iOS rule on the main player. To be verified on an iPhone when the band is built; until then "automatically" means "tries to", and the design screen has to include the fallback state.

## Infrastructure and money
Dev Supabase project is separate from production. Production needs Supabase Pro (free tier has 5 GB egress and pauses), Vercel Pro (Hobby is non-commercial), Resend (free is 100 emails/day; Pro for the launch month). Domain ohun.ng is registered at Whogohost with DNS on Cloudflare.
