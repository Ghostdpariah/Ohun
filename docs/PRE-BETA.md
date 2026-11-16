# Pre-beta: what is left for you to do

Only human tasks, in the order to do them, each with a one-line "Done when". Nothing here is code. Drawn from STATUS.md, docs/RUNBOOK-production.md, docs/captcha.md and docs/email-templates.md on 2026-11-16, assuming none of it has been done: delete or tick off what you have already done.

- Report a failure to me by **step number and what you saw**. A test that finds a bug is the only thing that turns into code work.
- Names of variables only, never values, in chat. Secrets go from the service that shows them straight into the service that needs them.
- Steps 2 and 3 are slow and run in the background: **start them right after step 1** and carry on with the rest.
- **Nothing goes to production until steps 5 to 8 have passed, step 2 has produced lawyer-approved text, and step 4 has switched the captcha on.** That is STATUS.md's rule.

## 1. Decide

Answer the ten "Decide first" items at the top of docs/RUNBOOK-production.md (production address, region, account owners, plans, sender address and DMARC, contact mailbox, first admin and first manager, emails per hour, campus limits, backups), and the one open product question in STATUS.md: **a terms-version bump currently stops playback mid-track until the listener consents. Keep that, or exempt `/api/play`?**
**Done when:** all eleven answers are written down and sent to me.

## 2. Send the legal text to a Nigerian lawyer (slow: start today)

Send content/terms.md, content/privacy.md and the "Open questions for the lawyer" at the end of the privacy draft. Both are drafts, not legal advice.
**Done when:** you have the lawyer's replacement text for both, plus a contact address for the privacy page, and have handed it to me to put in the files.

## 3. Business paperwork (slow: start today)

The founder agreement, the artist terms, written commitments from the first artists, and the student interviews (ROADMAP.md, section 5).
**Done when:** each exists in writing and is signed or recorded where it needs to be.

## 4. Captcha on development

docs/captcha.md, steps 1 to 3 for **widget 1 (development and preview)**: create it in Cloudflare, put its site key in `.env.local` as `NEXT_PUBLIC_TURNSTILE_SITE_KEY`, put its secret in the **development** Supabase project and switch on "Enable CAPTCHA protection". Add the line `NEXT_PUBLIC_TURNSTILE_SITE_KEY=` to `.env.example` by hand. Restart `npm run dev`.
**Done when:** `/signup` on localhost shows the check, a link request through it sends the email, and the Supabase dashboard shows CAPTCHA protection on.

## 4a. Error monitoring (optional, 15 minutes)

docs/sentry.md: create the free Sentry project, put its DSN in `.env.local` as `NEXT_PUBLIC_SENTRY_DSN` and in Vercel (Preview and Production), add the email alert for new issues. Add the line `NEXT_PUBLIC_SENTRY_DSN=` to `.env.example` by hand.
**Done when:** `throw new Error("sentry test")` in the browser console on localhost shows up in Sentry with no email, query string or user in it, and the alert email arrives.

## 5. Vercel preview, then the iPhone

1. GitHub: a new **private** repository `ohun` with nothing ticked, then `git remote add origin https://github.com/YOUR-USERNAME/ohun.git` and `git push -u origin main`.
2. Vercel: Add New, Project, import `ohun`, name it `ohun`, Deploy with no variables. That first build is a Production build that fails at runtime: ignore it.
3. Vercel, Settings, Deployment Protection: **All Deployments**.
4. Vercel, Settings, Environment Variables, **Preview only**, these names: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `NEXT_PUBLIC_SITE_URL` (`https://ohun-git-preview-YOUR-SLUG.vercel.app`, for the branch `preview` only), `NEXT_PUBLIC_TURNSTILE_SITE_KEY` (widget 1), `RATE_LIMIT_PEPPER` (a new `openssl rand -hex 32`, Secret), `RESEND_API_KEY` (Secret), `EMAIL_FROM`, `APPLICATIONS_NOTIFY_EMAIL`, and optionally `NEXT_PUBLIC_SENTRY_DSN` (step 4a).
5. Add the preview host to widget 1's hostnames (docs/captcha.md, step 1).
6. `git push origin main:preview`. Open the preview URL, sign in to Vercel when asked.
7. Supabase (**development**): Authentication, URL Configuration, Redirect URLs: add the preview URL with `/auth/confirm` (keep the localhost one; leave Site URL alone). Then paste the two **RedirectTo** email templates from docs/email-templates.md into the Magic Link and Confirm signup tabs. One development project now serves localhost and the preview, and the link works in any browser.
8. On the iPhone, in Safari: open the preview URL, sign in to Vercel, request a link and open it from Mail (any browser works now; you end up signed in in the one that opened it). Then check (a) the band on `/matches` plays or shows "Tap to play"; (b) tapping the photo halves changes the photo, **including a tap where your finger wobbles a little**; (c) a swipe of more than about 90 px decides (right is hi, left is pass); (d) audio keeps playing with the screen locked.

**Done when:** the preview opens on the laptop and the iPhone, you can sign in on both, and (a) to (d) each work or you have sent me what you saw. If a tap does nothing or a swipe never starts, say which: the three numbers that govern it are in src/lib/matches/gesture.ts.

## 6. Browser passes against the real development database

Use a member, an artist, a manager and an admin account (two members, so one can block and report the other).

- **6a. Matching (M4), never seen in a browser:** the swipe on a phone; handles saved with a local number such as `08031234567`; Connections with a row that has no handle; the mutual screen from both sides; the no-photo state; and, with fewer than 20 published tracks, a queue that equals the tracks you do not own and reshuffles when it runs out.
  **Done when:** each behaves as described in STATUS.md, "Matching (M4)".
- **6b. Referral step 2, never seen in a browser:** `/become-artist` in its four states, `/admin/artist-requests` (approve and decline), the approval, decline and application-arrived emails actually arriving, and `/admin/team` with real roles (Member, Manager, Admin; the last admin cannot be removed; removing an admin asks twice). Look at your own `/profile` for the "Invited member" badge.
  **Done when:** every screen renders, the three emails arrive, and every role change does what its label says.
- **6c. Safety (M5):** block from the expanded card, from Connections and from an artist page, and unblock in Settings; report a person (from the expanded card, Connections, an artist page) and a track (from a feed row, the hero card, Now Playing and a chart row), with and without "Also block"; as a manager take down a track and a photo, suspend, and as an admin reverse and lift; as the owner see "Taken down after a report" in the studio, the removed photo slot ("Can't be changed"), the removed no-photo screen and `/suspended`.
  **Done when:** each of those does what STATUS.md, "Safety (M5)", says, the new-report email arrives without naming the reporter, and a suspended member can sign out and nothing else.
- **6d. Chart and events (M6):** open `/feed`, `/matches` and Connections, and tap a WhatsApp and an Instagram handle; then read your own events in the SQL editor, with your sign-in address in place of the placeholder: `select e.name, e.detail, e.event_day from public.app_events e join auth.users u on u.id = e.user_id where u.email = 'YOUR-SIGN-IN-ADDRESS' order by e.created_at;`. Open `/chart`: it shows the last completed Monday to Sunday, so plays made this week do not count until Monday, and "The first chart drops Monday" is the right answer until a deliberate play exists from before this week began (STATUS.md, "M6", has the three states).
  **Done when:** one `active_day`, one `matches_opened` and one `handle_tapped` per platform appear for you, repeats add nothing, and `/chart` shows the state its data calls for.

## 7. Check the cron job ran

The morning after 0032 was applied, in the development SQL editor: `select j.jobname, d.status, d.start_time from cron.job_run_details d join cron.job j using (jobid) order by d.start_time desc limit 5;`
**Done when:** a run of `cleanup-rate-limit` shows status `succeeded`.

## 8. Check the sign-in link properly

docs/email-templates.md, "Check it", steps 1 to 5, with the RedirectTo templates you pasted in step 5 (item 7).
**Done when:** a link requested on localhost points at localhost and one requested on the preview points at the preview, a link opened in a different browser signs you in, a second open says it has expired, and a brand-new address through a join link gets the **Confirm signup** email and finishes onboarding.

## 9. Production, following docs/RUNBOOK-production.md in order

Do the runbook's four "Gates" first; they are steps 5 to 8 above plus the lawyer's text. Then:

- **9a. Accounts and project** (runbook steps 1 and 2). **Done when:** two-factor sign-in is on for Supabase, Vercel, Cloudflare, Resend and WhoGoHost, and `ohun-production` exists in the chosen region on the Pro plan with `private` not exposed.
- **9b. Database** (steps 3 to 5): deploy the app commit `321238c` before 0032; apply 0001 to 0032 in order; seed; check the schema; check the buckets. **Done when:** `npm run check:schema` run against production returns "No rows returned" and the bucket query matches the runbook's table.
- **9c. Email and auth** (steps 6, 7 and 8): the Resend production key, custom sender, the Supabase production auth settings, the two templates, the production Turnstile widget and its secret. **Done when:** a sign-in email from the production sender reaches Gmail with SPF and DKIM passing.
- **9d. Hosting and DNS** (steps 9 and 10): Vercel production variables, function region, domain, the Cloudflare records. **Done when:** the production address loads over https with no warning and `/signup` shows the security check.
- **9e. First admin** (step 11). **Done when:** you are an admin, the cofounder is a Manager at `/admin/team`, and the campus limits are set.
- **9f. Checks on a phone** (step 12). **Done when:** all ten checks in the runbook pass.
- **9g. Domain renewal** (step 13). **Done when:** the expiry date is in your calendar twice, auto-renew is on at WhoGoHost, and the nameservers are still Cloudflare's.

## 10. Uptime monitor

Once ohun.ng is live, add a free UptimeRobot HTTP(s) monitor on https://ohun.ng, checking every 5 minutes, with email alerts.
**Done when:** a test alert reaches the inbox.

## 11. Go live

Vercel, Deployment Protection, **Standard Protection**; put the lawyer's text in place and set the terms version at `/admin/links` (runbook step 11.7); the cofounder creates the first campaign link and shares it.
**Done when:** a person you do not know opens that link on a phone, joins, and reaches the feed.

## Not on this list, on purpose

Code work: orphaned-upload cleanup and a cap on unpublished uploads (ROADMAP.md, section 5), the Continue-button page for email scanners (docs/email-templates.md), rate limits on reports and blocks (POST_BETA.md). None blocks the beta.
