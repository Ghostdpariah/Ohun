# Decisions and why

## Product
- Music is the identity and the hook; dating is one intent among several. The five, fixed by profiles_intents_known in 0021: "friends", "jam partners", "events", "network", "meet someone". "Meet someone" is visible to a person only if they chose it too; the other four are shown freely. It replaced "open to something more" (0006), which was deleted from existing rows rather than renamed — a vague openness and naming what you want are different statements, and carrying the old pick across would have answered that question on somebody's behalf. Anyone affected is asked again by the intents gate.
- At most 4 of the 5 intents (profiles_intents_max, deliberately left at 4 by 0021). Nobody can pick everything, so a filled column always carries a preference rather than a shrug — which is the only reason the column is worth matching on.
- Retention hooks (unproven; measure in the beta): artists checking their numbers, a weekly campus chart, fresh drops. Not intents.
- Launch is OAU only (testing ground; scale-out undecided). The name must not contain OAU. "OAU" appears only as a plain-text pill. Never use official OAU crests or logos.
- Audio: campus artists upload their own tracks (10 MB, mp3/m4a; the max of 5 published was dropped in 0026). Mainstream songs are metadata only (title/artist via the iTunes search from the browser; no Apple artwork or previews stored). No general streaming catalog. No in-app chat (a WhatsApp/Instagram handoff after mutual consent). No video, no feed posts. Other creatives and news come after the beta.
- The theme follows the device by default. Anybody with no stored choice gets System, which resolves to light or dark from prefers-color-scheme before first paint, and Settings shows System selected for them. A stored Light or Dark is never touched, so nobody who has chosen is changed. This replaces "light by default": a first impression that matches the phone is better than one that does not, and on a campus where dark mode is common it is the less jarring one. The cost is that the dark palette is now the FIRST screen for a large share of new members rather than something they opt into, so dark has to be checked on every screen, not only the ones somebody toggled it on for. The :root block in tokens.css stays the light palette as the pre-script paint.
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
- Photos and tracks: an owner removes their own through the status and clear functions. A takedown after a report is a separate act by a manager, decided in M5 (Safety, below). It SUPERSEDES the earlier "takedown is manual for the beta".

## Safety (M5)
Decided after the M5 staleness audit. The audit itself is in the conversation record; the rulings are here. Landing order is at the end.

BLOCKS
1. A block is SILENT and SYMMETRIC, for everyone, artists included. A blocked pair never sees each other anywhere, in either direction: stacks, connections, photos, the feed, artist pages, the ambient band, plays. When a member blocks an artist the artist's music disappears for that member; when an artist blocks a member the member loses the artist's page and tracks. A block deletes the follows between the two in BOTH directions. Saves stay and are filtered, so they return with an unblock.
2. Blocks are HISTORY. Unblocking sets unblocked_at and never deletes the row; re-blocking adds a new one. An ACTIVE block filters everything. A pair that has EVER had a block is a severed connection that never returns, even after an unblock. That rule reaches FOUR places and not one. A connection is only two mutual hi rows, and three things read them: my_connections() (the list and its handles), decide_match() (whether a hello is mutual, which is what hands handles back) and can_view_photo() (whether a matches-only photo is visible). All three must agree or the rule leaks. The fourth is my_matches(): an unblocked pair that never decided would otherwise reappear in each other's stack, where every swipe is pointless because decide_match() will never make them mutual. It is filtered both when the stack is built and on every read of it.
3. The way in is three handles, none a person id: an offer (the expanded card), a connection (a Connections row) and an artist id (an artist page, public by design). "Blocked people" in Settings lists only the blocks the member MADE, to see and undo them. A block made of the member is never listed anywhere.

REPORTS
4. A member can report a person or a track, with a reason, and can block at the same time. A report about somebody's PHOTOS is a person report with the reason "Inappropriate photos": there is no separate photo report. A manager sees the person's Everyone and Matches-only photos, never Hidden ones, through the open report, and can take down any one of them. One OPEN report per reporter per item. The free text is optional, required for "Something else", and at most 500 characters. The reporter is stored and is NEVER shown to a manager; only an admin can read it, in SQL. The queue groups by item with a count. The reporter is told "We review every report."
5. A new report emails APPLICATIONS_NOTIFY_EMAIL.
6. Nobody acts on a report about themselves or about their own content.
7. A manager sees a hidden or taken-down item ONLY through an open report about it, never by browsing.

TAKEDOWN (supersedes "manual for the beta")
8. A manager can take down a reported track or photo from /admin/reports. Only an admin can reverse it.
9. A track has a new status, 'taken_down', widened everywhere the closed list appears: the tracks_status_known check, the status types in src/lib/tracks/queries.ts, and the studio filters. Every SQL reader tests status = 'published', so a new value is excluded everywhere without touching them, which is why it is a status and not a column. A photo takes a new visibility value, 'taken_down', and set_photo_visibility refuses to change it. A takedowns table records the item, a snapshot of the path, the previous visibility, who acted and when. A reversal restores 'published' or the previous visibility. A taken-down item disappears from the feed, artist pages, ambient, matching and plays.
10. The owner is emailed (src/lib/email/send.ts, reply-to APPLICATIONS_NOTIFY_EMAIL) when an item is taken down, when a member is suspended, and when either is reversed. The email names the item and never the reporter or the report text. In the app the studio and the photo slot say "Taken down after a report".

SUSPENSION (new scope)
11. A manager can suspend a member, and only through an open report about that person. Only an admin can lift it. A manager or an admin must be demoted by an admin before they can be suspended, nobody suspends themselves, and the last active admin can never be suspended. (0030 builds this as: suspend_member() refuses, in order, a manager caller who is not one, oneself, a person with no open report, the last admin, a manager or admin who has not been demoted, and somebody already suspended.) A suspended member is invisible everywhere (stacks, connections, feed, artist pages, ambient) and sees a suspended screen (design/screens/suspended-*), which states the fact only, with no reason, and says to reply to the email to contest it. Suspension deletes nothing, so lifting it restores everything.
    - Referral: redeeming a link whose OWNER is suspended is refused with the same message as an inactive link. Nothing is deactivated, and the link's own active flag is untouched.
    - Suspended members still count toward the member cap: they hold a seat.
    - The state is profiles.suspended_at plus a suspensions history table, both written by ONE function in one transaction.

OTHER
12. No rate limits on blocks or on "Report a problem" for the beta. docs/POST_BETA.md carries it. Reports of a person or a track ARE limited (0038, bucket `report`, 10 per member per hour, keyed on an HMAC of the member id like `oau_code`), because each report emails up to 50 managers and unlimited reports could use up the day's email quota and block sign-in emails. The limiter fails open: a report is never lost to a broken counter.
13. Landing order: 0029 blocks and every filter, with test 15; then the block screens; then 0030 reports, takedowns and suspension; then /admin/reports; then the owner-facing states.
14. ACCEPTED for the beta, recorded in docs/SECURITY.md: a cover URL already issued (the bucket is public) and a signed audio link (an hour) survive a takedown until they expire.

## Matching (M4, FROZEN 2026-11-13; SQL built in 0027 and 0028, app layer built)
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

SUPERSEDED 2026-11-17 for the OAU student-email check (see "OAU verification" below); still true of photo or pose verification, and of any badge that says more than its check proves. Original: NO verified badge, and nothing in M4 implies one. Hard rule 6 holds here exactly as everywhere else: there is no check behind it, and a badge that means nothing is worse than no badge. The real thing is in POST_BETA as a must-have by scale, behind actual pose-matching and a dispute path.

Per-card reason, as before ("You both follow X").

AMBIENT MUSIC, DECIDED 2026-11-14, with the mechanics fixed the same day. A campus track plays in a band at the top of the matches screen while the member swipes. Not gated, not forced, and silence from the member is just silence. It delivers artist exposure as a byproduct of the match flow, without the signal-corruption cost of a gate. How it works:

1. One queue per matching session, about 20 tracks. Swipes do NOT change the song; tracks play through. Half the queue comes from the viewer's taste (followed artists, picked genres) and half is random published tracks, shuffled together. Never the same artist twice in a row, and never the viewer's own tracks. With fewer than 20 published tracks, the queue is all of them, shuffled.
2. Ambient plays log to track_plays with source = 'ambient', on the same start or threshold rule as feed plays, and are excluded from the charts, my_track_stats() and the "active" definition in 0018. Nothing today can tell them apart, because record_play(p_track_id) takes no source, and two existing readers would count them: my_track_stats() and the "active" definition in 0018, which feeds the referral counts and the ranking of links. Nothing in 0027 reads track_plays, so the matching signal is unaffected today. The column and the readers' filters arrive in 0028.
3. Tap measurement. The artist name on the band links to the artist page. Opening it logs one tap: at most one per user, per track, per Lagos day. Tap rate = taps / ambient plays. That rate is the gate for any future paid placement, and no threshold is set until beta data exists.
4. iOS autoplay. play() is tried once when the band mounts. If the browser refuses, the band shows the "Tap to play" state, and a ✓ or ✗ tap resumes playback ONLY while the band is in that blocked state, never after the member has pressed pause. Audio already unlocked by an earlier tap in the same session plays through. This is a design constraint, NOT a tested fact, in the same family as docs/SECURITY.md lesson 6; it is to be verified on an iPhone when the band is built. The design includes the fallback state (match-expanded-*.html draws it).
5. Paid priority rotation is a future monetization item, not beta scope, and nothing for it is built. The shape it would take — a labelled "Promoted" slot, at most 1 in 5, gated on the tap rate — is in docs/POST_BETA.md.
6. Ambient ships as part of the M4 app work. The matches screen is built with the player band in place, not with an empty gap left for it.

The Connections badge on the matches screen shows the TOTAL number of connections, not an unread count. There is no new column for it: it is the number of rows my_connections() returns.

The expanded card never shows a count of hidden or Matches-only photos. "Some photos only unlock if you both say hi" is the whole of what it says.

"Report or block" on the expanded card was held back until M5, because the sheet it opens did not exist and a button that goes nowhere is worse than none. M5 turns it on. Built 2026-11-15 as "Block <name>" only, opening the block confirmation directly; it becomes "Report or block", opening the options sheet, when 0030 lands.

APP-LAYER RULINGS, 2026-11-14, after the staleness audit of the M4 scope against 0027 and the code:

A. my_matches() stays as it is, and the reason string it returns is rendered as-is. The full sentence in the matches design ("You both play Kemi O. and DJ Lumi, and you both love Afrobeats") is only an example. A new match_detail(p_offer_id uuid) returns what the card and the expanded card need beyond that: the candidate's photo paths set to Everyone, in slot order; the artists both people follow (artist id, name, photo path or null); the pinned songs both people share (a source id, title and artist name); and the genres both people picked. It never returns the candidate's id. An offer that is not the caller's, or does not exist, raises P0047; one already decided raises P0048. Two limits are worth stating. The photo paths carry the candidate's uuid inside them, which is the leak already accepted in docs/SECURITY.md; no other field does. And a pinned song has no campus track id, because mainstream songs are metadata only, so the song's identifier is its Apple source id, null for a manual pin.

A2. Photos and data use. match_detail is called when a card becomes the top card, and the next card's is prefetched; nothing further ahead. Photo 1 loads up front and each later photo loads only when the member taps to it. Signed URLs are created only for photos about to show, the 300 second lifetime is kept, and a URL that expires while the page is open is re-signed. The expanded card uses the same match_detail result, with no second call.

B. record_ambient_play(p_track_id) writes ambient plays, on the same 30 second rule as the feed, and dedupes for 30 minutes within source = 'ambient'. record_play() keeps its signature and its dedupe is scoped to source = 'feed'. Without that scoping an ambient play of a track would suppress a deliberate play of it for half an hour, which undercounts real listening.

Q2. ambient_queue() returns each track's artist id, because the band links to the artist page. An artist id is already public, which is why the feed carries it too.

Q3. Ambient takes over the player only when nothing is playing. If feed audio is PLAYING when /matches opens, ambient does not start: the mini-player stays and no band is shown. On leaving /matches the feed queue is restored paused. Nothing ever resumes on its own.

Q4. Contact handles live on a /profile/handles sub-page built from the profile-handles screen, linked from a row in /profile that shows which handles are set. The prompts on /matches link with ?from=matches, and a successful save returns to /matches for that and to /profile otherwise, with a brief "Handles saved" where it lands. A refusal stays on the form.

Q7. Handle input is normalised, in the form and again in the server action, by the same rules. Instagram: strip whitespace and one leading @. WhatsApp: strip spaces and dashes, and turn an 11-digit number starting with 0 into +234 followed by its last 10 digits; anything else must match the 0027 regex as it stands. The mutual screen says "can see your handles" only when the viewer has set one; otherwise it says "Add yours so <name> can reach you too", linked to /profile/handles. (The profile-handles design draws 08031234567 as an error. Under this rule that number is accepted, and the error state is for numbers that stay malformed after normalising.)

Q8. Artist handoff. Following the artist name in the band does not stop the music. Before navigating, the player leaves ambient mode with the current track kept at its position and the mini-player visible. From that moment it is a FEED play: the 30 second counter starts over so ambient seconds never count toward record_play(), and the saved feed queue is replaced by this track and not restored. The tap is still logged, fire and forget, and navigation never waits.

Q9. Empty on load. If my_matches() returns no cards when the page loads, there is no band and no music. A stack that empties during a session keeps its band.

Q10. Failed hi. If decide_match() errors on a hi, the card goes back on top with "That didn't go through. Try again." near the buttons. A failed pass stays silent and the card returns on reload.

Q11. Reshuffle seam. When a new ambient queue arrives and its first track is by the artist who just played, the first two tracks swap, if there are two.

NEW. On /matches, when the viewer has no handles, a one-line banner above the band reads "Add WhatsApp or Instagram so matches can reach you", linked to /profile/handles.

The screens were trimmed to what the schema supports: each Connections row says "Connected X ago" instead of showing shared music, and the expanded card's artist rows carry no genre label, because artists have no genre column.

## M6 chart and events
M6 CHART AND EVENTS, DECIDED 2026-11-15, after the staleness audit of the M6 entry against 0028 to 0030 and the chart design. SQL in 0031.

Scope: the chart and the events are PRE-BETA; the analytics dashboard is POST-BETA (POST_BETA.md). Events come first because they cannot be backfilled.

THE CHART
1. It is the last COMPLETED Africa/Lagos week, Monday 00:00 to Sunday 24:00, shown from Monday, with movement against the week before it. Before the first week completes the screen says "The first chart drops Monday". There is no snapshot table: both weeks are computed from track_plays when asked. A track that is on this chart and was not on the week before is "New", but only when the week before had a chart; the first chart carries no badges.
2. Rank by distinct listeners, then plays, then saves made in the window, then the earlier-published track. The track id is the last word, so two identical tracks still come out in the same order. Saves by the artist themselves do not count (a small departure from the ruling's wording). The top 20 are shown.
3. Own plays are excluded from the chart AND from my_track_stats(), in the same migration, so the studio number and the chart agree. record_play() has never refused them and the player has no guard, so the read side is the only place they are kept out. Ambient plays were already excluded (0028).
4. Plays by a SUSPENDED listener are excluded. Plays by a blocked listener are not: a block is a private relationship and says nothing about whether the listening happened.
5. Blocked or suspended ARTISTS are filtered per viewer BEFORE ranking. Ranking first would leave a gap, and a gap is a visible shape for somebody a block promises to make invisible (Safety 1). Only published tracks count, so a takedown or a removal drops a track from every week.
6. No All time tab. It would collide with the 12-month retention rule, so it returns when that rule is settled.
7. The chart returns rank, track id and movement, and no person id, listener count or play count. The app reads the track through the normal tracks read, whose policies apply the same hiding, so there is one definition of what a viewer may see.

EVENTS
8. app_events is insert-only, written by ONE closed-set function, log_app_event(): active_day (the member opened the app), matches_opened, and handle_tapped, whose detail is the PLATFORM, whatsapp or instagram, and nothing else. An event NEVER stores another person's id. That is structural: the only id is the actor's, the detail is a CHECK over two words, and the function accepts no id. No client grants; the only way in is the function and the only way out is the SQL editor. It cascades with the member.
9. At most one per Lagos day for each event, and per platform for handle_tapped. The ruling asked for this of active_day; it is applied to all three because the beta's questions are "did they, on day N" and not "how many times", and because it bounds what a browser can write to four rows a member a day. If a count is wanted later it is one dropped index away.
10. The privacy draft gets a line for them. The draft was accurate about M1 to M3 and does not yet cover what M4 and M5 added (match decisions, contact handles, blocks, reports, suspensions); the lawyer's version has to.

RETENTION
11. A manual 12-month delete in docs/queries/delete-old-rows.sql, for track_plays, ambient_taps and app_events. Not scheduled.

THE APP SIDE, 2026-11-15
12. active_day is reported by the signed-in shell once per Lagos day, when the page is visible, and again when the Lagos date has changed since the last report and the page becomes visible. matches_opened is reported by /matches. handle_tapped is reported by the links to a matched person's WhatsApp or Instagram on the mutual screen and on Connections, carrying the platform only. The invite share to WhatsApp is not a handle tap. None of it ever blocks, redirects or shows anything.
13. /chart has three states and two different sentences: "The first chart drops Monday" when chart_week().ready is false, and "No chart this week" when it is true and weekly_chart() returns nothing for this member. Neither blames the member. There are no tabs, because a single tab is not a tab; the week is printed under the title.
14. Every chart row has the track ⋯, like the other places a track is listened to. The leader card is taller than the design's to give it room.

## OAU verification and the richer profile (decided 2026-11-17; SQL written in 0037, not applied)
1. WHAT "VERIFIED" MEANS, DECIDED 2026-11-17: the holder of the account received a one-time code at an address ending exactly in @student.oauife.edu.ng and typed it back. It does not mean current enrolment (a mailbox can outlive it), identity or age. CLAUDE.md hard rule 6 now says exactly that and no more. Members are still "Invited members". The badge reads "OAU verified" and is TAPPABLE: tapping it shows "Verified with an @student.oauife.edu.ng email. It doesn't confirm identity or age." The first verify screen's headline is "Verify your OAU student email" (the design's "Get OAU verified" and "Show you're really at OAU" are superseded: they claim more than the check proves). Nobody writes "verified student", "real" or "confirmed" about a person.
2. THE DATABASE STORES ONLY HASHES, made by the server with its secret pepper: of the student email and of the code. It never holds or returns the address in the clear; the member sees it masked (first character, three dots, the domain) during the flow only. The mask is stored with the pending code so the code screen survives a reload.
3. THE DATABASE CANNOT CHECK THE DOMAIN OR THAT A CODE WAS EMAILED, so the one function that starts a verification, request_oau_code(), answers only to the server's key (the same server-only key as notification_recipients(), 0035). Without that, any member could mark themselves verified from the browser by inventing two hashes. verify_oau_code() needs no key.
4. LIMITS, DECIDED: a code lives 10 minutes, five wrong attempts kill it, 60 seconds between codes, 5 codes an hour per member (bucket oau_code, keyed on an HMAC of the member's id) and 3 codes an hour per student email (bucket oau_email, keyed on the student email hash), both in the rate limiter, widened in the guard and the CHECK together as 0020 did.
5. ONE STUDENT EMAIL, ONE ACCOUNT: unique on the email hash. Deleting the account frees it; suspending does not. The app REFUSES an address with a plus sign in its local part, with a plain message, because Microsoft 365's plus-addressing would otherwise let one student verify many accounts.
6. NOTHING IS SAID ABOUT WHETHER AN EMAIL IS ALREADY USED when a code is requested: that would answer "does this student have an account?" for anybody who types their address. It is said at verify time, to somebody who has just proved they own the mailbox.
7. RANKING: +2 in my_matches for a verified candidate, the weight of two shared genres, added after the music test so it never admits anybody (a candidate still needs a shared artist, song or genre) and one shared song (4) still outweighs it. Music still decides the order. The reason text never mentions verification.
8. THE BADGE shows on the profile, the match card, the expanded card, Connections rows and the artist page. It is not a gate: nothing is withheld from an unverified member.
9. THE ABOUT-YOU FIELDS (all optional): COURSE (the label is "Course", the column is profiles.course; free text, up to 60; the app suggests from src/lib/profile/courses.ts, a third-party list, myschool.ng's OAU course listing, checked by the team), level, up to four music skills, and one of four prompts with an answer of up to 120 characters. They are shown on the match card to whoever is shown that card, like the name and genres. They are reportable through the existing "Something else" reason.
10. THE SUGGESTED OPENER on a mutual match is built on the device from templates, using a shared artist and the other person's skills or prompt. No AI, nothing stored.
11. The data export includes the new fields and the verification date, never the address or its hash. The privacy draft carries lines for both.
12. THE STUDENT-EMAIL HASHING SECRET IS OAU_EMAIL_PEPPER (server only, set in .env.local and in Vercel Production). It hashes the student email and NOTHING ELSE: the code hash and the member rate-limit key use RATE_LIMIT_PEPPER with their own prefix, so a rotation of that one cannot touch verification. OAU_EMAIL_PEPPER MUST NEVER BE ROTATED OR LOST. A different value hashes every address differently, so every student who has verified could verify a second account, and one-email-one-account is silently gone; a lost value cannot be recovered from the hashes. A copy lives in a password manager, and it is not the same as any other secret.

## Infrastructure and money
Dev Supabase project is separate from production. Production needs Supabase Pro (free tier has 5 GB egress and pauses), Vercel Pro (Hobby is non-commercial), Resend (free is 100 emails/day; Pro for the launch month). Domain ohun.ng is registered at Whogohost with DNS on Cloudflare.
