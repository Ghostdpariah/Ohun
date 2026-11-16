# Post-beta

What the closed beta deliberately does without, and what has to be in place
before the app carries real numbers of people. Nothing here is beta work: an
item landing in this file is a decision to ship without it for now, with the
reason written down.

## Must have by scale

- Per-artist upload rate limit (e.g. 10 uploads/hour) — the count cap was removed in beta; a rate limit on the upload path is the real abuse control at scale.
- **Search: a rate limit, and a trigram index.** Each search is three small reads (tracks by title, artists by name, then those artists' tracks) and the screen's 250 ms debounce is not a limit, so a script can run them as fast as the database answers. And a leading-wildcard ILIKE scans both tables. Both are nothing at closed-beta size; at thousands of tracks add a pg_trgm index on tracks.title and artists.artist_name (a migration) and a search bucket in check_rate_limit() (widen both places, as below). The screen also does not keep the text when you leave it; if that is wanted, keep it in sessionStorage, not the URL (the URL would put every search in the server logs).
- **Rate limits on reports, blocks and problem reports.** The beta has none, and nothing stops a member filing reports or blocking people as fast as they can click, which is both an abuse route and a way to bury the review queue. A repeat report of the same item also re-sends the new-report email to APPLICATIONS_NOTIFY_EMAIL, because file_report() returns the first report and the action cannot tell; a rate limit, or file_report() saying whether the report is new, closes it. check_rate_limit()'s bucket list is closed in TWO places, the guard in the function and the CHECK on signup_attempts.bucket, so a new bucket has to widen both together (0020 is the worked example).
- **Proxy match photos through /api/match-photo/<offer_id>.** Signed URLs for match photos currently embed the candidate's profile uuid as the first path segment, leaking a stable cross-session identifier. The realistic threat is correlation (a user tracks that rank-7 today is rank-12 last week). Proxy the image through a route handler the way /api/play/[id] already proxies audio; the browser sees only an offer id. Trigger: correlation-based abuse appearing in /admin/reports (M5), or an M5-era block/report feature that would use the pattern as a signal. Cost: match-photo egress moves from Supabase direct to Vercel; measure the shift before committing.
- **Photo verification and verified badge.** AI pose-matching (external service like Microsoft Face API, or self-hosted) with a verification flow, stored verification state, and a dispute path. Combats impersonation at scale. No badge ships without actual verification — a badge that means nothing is theater. Trigger: when impersonation complaints or catfishing reports start appearing in /admin/reports (M5).

## Should have for growth and retention

- **Analytics dashboard** (play counts per track, listeners by time, cohort retention, as a screen). POST-beta, settled 2026-11-15. What is pre-beta is the weekly chart and the retention EVENTS (app_events, 0031), which are logged from the first day so this dashboard has something to read; until it exists they are read by hand in the SQL editor. Already roadmapped.
- **Schedule the 12-month delete** (docs/queries/delete-old-rows.sql) with pg_cron or similar once there is anything old enough to delete, which is not before late 2027.
- **campus_counts() for /admin/links top panel** — the progress bars the design asked for but we couldn't honestly build without a new SECURITY DEFINER function.
- **Photo reordering in the grid** — drag or arrow buttons. Not critical but asked-for.
- **Public artist pages** (visible to non-members as a growth funnel). Currently gated by is_member(). Opens a real decision about who sees what.
- **In-app chat** to replace the WhatsApp/Instagram handoff after mutual match. Bigger scope — moderation, reporting, abuse — but keeps users in-app.
- **Paid "Promoted" ambient slot.** Artists pay to appear in the ambient band on the matches screen. Labelled as Promoted, at most 1 in 5 tracks, and gated on the tap rate: the share of ambient plays that lead to a tap on the artist name (docs/queries/ambient-tap-rate.sql, once 0028 exists). No threshold is set until beta data exists. Not beta scope, and nothing for it is built.
- **Play the shared pinned song at the mutual-match moment.** When two people both say hi and share a pinned song, the song starts playing on the mutual screen. Needs its own look at the iOS tap rule (docs/DECISIONS.md, ambient item 4), since the mutual screen is reached by a tap on a card button, which may or may not count as the activation play() needs.
- **M4 beyond top-50 (infinite scroll of eligible matches).** Beta caps the visible stack at 50 ranked by score to prevent Tinder-style decision fatigue. If engagement is good but match quality drops, revisit the cap — the cost is just a code change. Trigger: review after 4 weeks of beta data.

## Scale infrastructure (trigger: 10K+ users or egress bill)

- **Cloudinary as CDN pull-through** (not primary storage — keep Supabase for RLS). The 1-day hedge for when egress becomes a real problem.
- **Multi-campus data partitioning** if the "scale to other universities" plan lands. Decide: shared tenant with campus_id column, or separate Supabase project per campus.

## Cleanup deferred by design

- **Drop migration for profiles.photo_path, profiles.photo_visibility, set_my_photo, clear_my_photo, PhotoVisibility type.** After a week of real usage, when nothing is still calling them.
- **Stale design screens** (profile-*.html now stale on photos and intents, artist-upload-*.html stale on the dropped track cap). Rebuild as components or delete.

## Could have (polish)

- **Accessibility pass** — WCAG review, screen reader testing.
- **SEO basics** for public pages (artist pages, when they exist for non-members).
- **Multi-language support** — Nigerian languages + English.
