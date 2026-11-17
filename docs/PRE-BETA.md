# Pre-beta: what is left for you to do

Only human tasks, in the order to do them, each with a one-line "Done when". Nothing here is code. Drawn from STATUS.md, docs/RUNBOOK-production.md, docs/captcha.md and docs/email-templates.md. Last updated 2026-11-16, after the hosting was set up. `[x]` is done, `[ ]` is open.

> **ohun.ng is NOT production.** It runs against the **development** Supabase project, behind Vercel's login. Everything on it is development data. **Launch = switch Vercel's Production variables to the production Supabase project, redeploy, then remove the protection** (docs/RUNBOOK-production.md, "READ FIRST").

- Report a failure to me by **step number and what you saw**. A test that finds a bug is the only thing that turns into code work.
- Names of variables only, never values, in chat. Secrets go from the service that shows them straight into the service that needs them.
- Steps 2 and 3 are slow and run in the background: start them whenever you can.
- **Nothing goes to production until steps 5 to 8a have passed, step 2 has produced lawyer-approved text, and the captcha is on in the production project.** That is STATUS.md's rule.

## 1. Decide

[ ] Answer the ten "Decide first" items at the top of docs/RUNBOOK-production.md (production address, region, account owners, plans, sender address and DMARC, contact mailbox, first admin and first manager, emails per hour, campus limits, backups), and the one open product question in STATUS.md: **a terms-version bump currently stops playback mid-track until the listener consents. Keep that, or exempt `/api/play`?** (The production address is in practice `https://ohun.ng`.)
**Done when:** all eleven answers are written down and sent to me.

## 2. Send the legal text to a Nigerian lawyer (slow)

[ ] Send content/terms.md, content/privacy.md and the "Open questions for the lawyer" at the end of the privacy draft. Both are drafts, not legal advice.
**Done when:** you have the lawyer's replacement text for both, plus a contact address for the privacy page, and have handed it to me to put in the files.

## 3. Business paperwork (slow)

[ ] The founder agreement, the artist terms, written commitments from the first artists, and the student interviews (ROADMAP.md, section 5).
**Done when:** each exists in writing and is signed or recorded where it needs to be.

## 4. Captcha on development: DONE

- [x] Turnstile widget `ohun` (hostnames `ohun.ng` and `localhost`, Managed); its secret is in the development Supabase project, "Enable CAPTCHA protection" is on; the site key is in Vercel and `.env.local`.
- [ ] A link request through the check actually sends the email (this is part of step 8).

## 4a. Error monitoring

- [x] Sentry project created (EU region); its DSN is in `.env.local` and in Vercel; `.env.example` carries the placeholder line.
- [ ] docs/sentry.md, section 3: the email alert for new issues (Alerts, Create Alert, Issues, "A new issue is created", email to you and the cofounder).
- [ ] Send a test error **from ohun.ng**: open the site in a browser and run `throw new Error("sentry test")` in the console.

**Done when:** the issue appears in Sentry with no email, query string or user in it, and the alert email arrives.

## 5. Vercel on ohun.ng (development database), then the phone

- [x] GitHub: private repository `Ghostdpariah/Ohun`; `origin` points at it.
- [x] Vercel: project `ohun`, production branch `main`, Deployment Protection = All Deployments.
- [x] Domain `ohun.ng` attached, `www.ohun.ng` redirecting to it, Cloudflare records DNS only.
- [x] Production environment variables set, with `NEXT_PUBLIC_SITE_URL=https://ohun.ng` (Settings, Environments, Production).
- [x] Supabase (development): Redirect URLs include localhost and ohun.ng, each with `/auth/confirm` and `/auth/callback`; the RedirectTo Magic Link and Confirm signup templates are pasted.
- [ ] **Delete the stray `preview` branch on GitHub.** It is unused; the preview-branch plan was dropped. From the repository folder: `git push origin --delete preview`
- [ ] **5a. Make `RESEND_API_KEY` and `RATE_LIMIT_PEPPER` Secret.** Pasting the `.env` imported them as Config. In Vercel, Settings, Environments, Production: delete each, then add it again, **one at a time**, as **Secret**. Copy the value first: if you no longer have the Resend key, make a new one in Resend; if you no longer have the pepper, `openssl rand -hex 32` makes a new one (it only resets the sign-in counters). Then **Redeploy**. While you are there, check every other row's type and that `NEXT_PUBLIC_SITE_URL` reads `https://ohun.ng`: a localhost value that came in with the paste is what put localhost links in the emails, and a name pasted twice keeps the first one.
  **Done when:** both show as Secret in the list, `NEXT_PUBLIC_SITE_URL` is `https://ohun.ng`, and a sign-in email still arrives after the redeploy.
- [ ] **5b. The phone, on ohun.ng.** On the iPhone, in Safari: open https://ohun.ng, sign in to Vercel when asked, request a sign-in link and open it from Mail. (While the protection is on, the email link opens fine in a browser that has signed in to Vercel; in one that has not, it stops at Vercel's login.) Then check (a) the band on `/matches` plays or shows "Tap to play"; (b) tapping the photo halves changes the photo, **including a tap where your finger wobbles a little**; (c) a swipe of more than about 90 px decides (right is hi, left is pass); (d) audio keeps playing with the screen locked; (e) open a sheet (a report, or Report a problem): it scrolls if it is tall, and the Android back button (or an iPhone edge swipe) closes it instead of leaving the page.
  **Done when:** you can sign in on the phone and (a) to (e) each work, or you have sent me what you saw. If a tap does nothing or a swipe never starts, say which: the numbers that govern it are in src/lib/matches/gesture.ts.

## 6. Browser passes against the real development database

Use a member, an artist, a manager and an admin account (two members, so one can block and report the other). Run them on localhost or on ohun.ng.

- [ ] **6a. Matching (M4), never seen in a browser:** the swipe on a phone; handles saved with a local number such as `08031234567`; Connections with a row that has no handle; the mutual screen from both sides; the no-photo state; and, with fewer than 20 published tracks, a queue that equals the tracks you do not own and reshuffles when it runs out.
  **Done when:** each behaves as described in STATUS.md, "Matching (M4)".
- [ ] **6b. Referral step 2, never seen in a browser:** `/become-artist` in its four states, `/admin/artist-requests` (approve and decline), the approval, decline and application-arrived emails actually arriving, and `/admin/team` with real roles (Member, Manager, Admin; the last admin cannot be removed; removing an admin asks twice). Look at your own `/profile` for the "Invited member" badge.
  **Done when:** every screen renders, the three emails arrive, and every role change does what its label says.
- [ ] **6c. Safety (M5):** block from the expanded card, from Connections and from an artist page, and unblock in Settings; report a person (from the expanded card, Connections, an artist page) and a track (from a feed row, the hero card, Now Playing and a chart row), with and without "Also block"; as a manager take down a track and a photo, suspend, and as an admin reverse and lift; as the owner see "Taken down after a report" in the studio, the removed photo slot ("Can't be changed"), the removed no-photo screen and `/suspended`.
  **Done when:** each of those does what STATUS.md, "Safety (M5)", says, the new-report email arrives without naming the reporter, and a suspended member can sign out and nothing else.
- [ ] **6d. Chart and events (M6):** open `/feed`, `/matches` and Connections, and tap a WhatsApp and an Instagram handle; then read your own events in the SQL editor, with your sign-in address in place of the placeholder: `select e.name, e.detail, e.event_day from public.app_events e join auth.users u on u.id = e.user_id where u.email = 'YOUR-SIGN-IN-ADDRESS' order by e.created_at;`. Open `/chart`: it shows the last completed Monday to Sunday, so plays made this week do not count until Monday, and "The first chart drops Monday" is the right answer until a deliberate play exists from before this week began (STATUS.md, "M6", has the three states).
  **Done when:** one `active_day`, one `matches_opened` and one `handle_tapped` per platform appear for you, repeats add nothing, and `/chart` shows the state its data calls for.
- [ ] **6e. Report a problem:** in Settings, send one with a short message, from a page you reached from somewhere else.
  **Done when:** the email arrives at `APPLICATIONS_NOTIFY_EMAIL` with your display name, the page you came from, the time in Lagos, your browser and the app version, and the sheet said "Sent, thank you".

- [ ] **6f. Notification recipients (migration 0035) and the key.** Review `supabase/migrations/0035_notification_recipients.sql`, apply it (`pbcopy < supabase/migrations/0035_notification_recipients.sql`, a new SQL editor tab, Run), then run test 22 (`(echo "begin;"; cat supabase/tests/22_notification_recipients_test.sql) | pbcopy`, "Run without RLS", 35 lines starting `ok`). Then, in this order:
  1. Make the key: run `openssl rand -hex 32` in the terminal and copy the 64 characters it prints.
  2. Put it in `.env.local` as a new line `NOTIFY_RECIPIENTS_KEY=` followed by the key, no quotes, and restart `npm run dev`.
  3. Make its hash: run `printf %s 'PASTE-THE-KEY-HERE' | shasum -a 256`. The first 64 characters printed are the hash. Do not copy the dash.
  4. In the SQL editor (a new tab) run `insert into private.notify_key (key_hash) values ('PASTE-THE-64-HASH-CHARACTERS') on conflict (singleton) do update set key_hash = excluded.key_hash, updated_at = now();`
  5. In Vercel, Settings, Environments, Production (and Preview if you use it): add `NOTIFY_RECIPIENTS_KEY` with the same key as a **Secret**, then Redeploy. (Not the hash: the key.)
  6. Open `/admin/team` as an admin. The line under the roster should say how many people get the email. If it says the key is missing or may not match, step 2, 4 or 5 is wrong; the emails keep going to `APPLICATIONS_NOTIFY_EMAIL` meanwhile.
  7. File a test report from a second account and check that everybody switched on got one email each and that somebody you switched off did not.
  **Done when:** step 6 shows the number you expect and step 7 matches the switches.
- [ ] **6g. Download my data and Delete my account (migration 0036).** First run this read-only query once and send me the result (docs: the header of 0036): `select conname, pg_get_constraintdef(oid) from pg_constraint where conrelid = 'storage.objects'::regclass and contype = 'f';`. Review and apply `0036_export_and_delete_account.sql`, then run test 23 (99 lines starting `ok`). Then in the browser:
  1. As a member with some data: Settings, Your data, Download my data. A file `ohun-my-data-<date>.json` arrives. Open it: your own name, email and handles; no other person's email or handle; connections and blocks as names only.
  2. With a throwaway member (made through an invite link): Delete my account, type DELETE, delete. It lands on "Your account has been deleted". Opening the invite link again starts a fresh member.
  3. With a throwaway ARTIST that has a track and a cover: delete it, then in the Supabase dashboard, Storage, `audio`, `covers` and `avatars` show no folder named after that user.
  4. As the only admin: the delete is refused with "You are the only admin".
  5. As a member with an OPEN report about them (file one from a second account): refused with "We cannot delete your account right now". Dismiss the report as a manager and it goes through.
  **Done when:** all five do exactly that.

## 7. Check the cron job ran

[ ] In the development SQL editor: `select j.jobname, d.status, d.start_time from cron.job_run_details d join cron.job j using (jobid) order by d.start_time desc limit 5;` (A free project that was idle may have been paused, which means no run.)
**Done when:** a run of `cleanup-rate-limit` shows status `succeeded`.

## 8. Check the sign-in link properly

[ ] docs/email-templates.md, "Check it", steps 1 to 5, against the RedirectTo templates that are already pasted. One development project serves localhost and ohun.ng.
**Done when:** a link requested on localhost points at localhost and one requested on ohun.ng points at ohun.ng, a link opened in a different browser signs you in (on ohun.ng, a browser that has signed in to Vercel), a second open says it has expired, a link request has gone through the captcha check, and a brand-new address through a join link gets the **Confirm signup** email and finishes onboarding.

## 8a. The five-student test, through a Vercel shareable link

[ ] **First, reset the development database** so the five start clean: read `docs/queries/reset-for-testers.sql`, then run its three parts one at a time in the DEVELOPMENT project's SQL editor (preview, the reset, the check), and empty the three storage buckets with the dashboard steps at the bottom of that file. It keeps only your admin account, as a fresh tester, plus the limits, the campaign links and the schema. **Done when:** Part 3 shows one account and one profile and the three storage rows read 0.

[ ] Create a campaign link at `/admin/links` (on the development database: these five are test members, and their accounts will not carry over to production). Then give five students access to the protected site with a Vercel **shareable link**: in the Vercel dashboard, the project, Deployments, the current production deployment, **Share**, **Anyone with the link**. Send each student the shareable link and the campaign link, and ask each to sign up on their own phone and use it for a few days.
Three things to know, from Vercel's docs and the way sign-in works: a **Hobby account may create only one shareable link in total**; the link is tied to a deployment, so check it still works after the next deploy [not confirmed: if it stops, make a fresh one]; and the **email sign-in link opens in a browser that must already have used the shareable link**, or it stops at Vercel's login. Tell students to open their email link in the same browser (Safari or Chrome) they used for the shareable link.
**Done when:** five students have signed in on their own phones and each has told you what worked and what did not.

## 9. Production, following docs/RUNBOOK-production.md in order

Do the runbook's four "Gates" first; they are steps 5 to 8a above plus the lawyer's text. Then:

- [ ] **9a. Accounts and project** (runbook steps 1 and 2). **Done when:** two-factor sign-in is on for Supabase, Vercel, Cloudflare, Resend and WhoGoHost, and `ohun-production` exists in the chosen region on the Pro plan with `private` not exposed.
- [ ] **9a. Song-search fallback (migration 0033).** Review supabase/migrations/0033_song_search_bucket.sql, apply it to the development project (SQL editor, `pbcopy < supabase/migrations/0033_song_search_bucket.sql`), then run test 20 (`(echo "begin;"; cat supabase/tests/20_song_search_bucket_test.sql) | pbcopy`, "Run without RLS", every line `ok`, 27 of them). Deploy the app commit first or after: either order is safe, the fallback works without it (it counts in server memory until the bucket exists) and 0033 only makes the limit shared and exact. Then on the phone that failed, search a song on /profile and check Sentry for "Pinned-song search failed" with `fallback=ok`. Apply 0033 to the production project with 0001 to 0032 (step 9b).
- [ ] **9b. Database** (steps 3 to 5): the app commit `321238c` must be deployed before 0032 (it is, on ohun.ng, once `main` has been pushed since); apply 0001 to 0032 in order; seed; check the schema; check the buckets. **Done when:** `npm run check:schema` run against production returns "No rows returned" and the bucket query matches the runbook's table.
- [ ] **9c. Email and auth** (steps 6, 7 and 8): the Resend production key, custom sender, the Supabase production auth settings, the two RedirectTo templates, and the Turnstile secret in the production project. **Done when:** a sign-in email from the production sender reaches Gmail with SPF and DKIM passing.
- [x] **9d-1. Hosting and DNS structure** (steps 9 and 10): Vercel project, domain, `www` redirect, Cloudflare records. Done on 2026-11-16, against the development database.
- [ ] **9d-2. Switch to production:** change Vercel's Production variables to the production Supabase project's (`NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`), a new `RESEND_API_KEY` and a new `RATE_LIMIT_PEPPER` (both Secret), then Redeploy. **Done when:** ohun.ng, still behind the login, signs you in against the production project and the development accounts are gone from it.
- [ ] **9e. First admin** (step 11). **Done when:** you are an admin, the cofounder is a Manager at `/admin/team`, and the campus limits are set.
- [ ] **9f. Checks on a phone** (step 12). **Done when:** all ten checks in the runbook pass.
- [ ] **9g. Domain renewal** (step 13). **Done when:** the expiry date is in your calendar twice, auto-renew is on at WhoGoHost, and the nameservers are still Cloudflare's.

## 10. Uptime monitor

[ ] Once ohun.ng is live, add a free UptimeRobot HTTP(s) monitor on https://ohun.ng, checking every 5 minutes, with email alerts. (While the protection is on, the monitor would only see Vercel's login page: do this after step 11.)
**Done when:** a test alert reaches the inbox.

## 11. Go live

[ ] Step 9d-2 done; then Vercel, Deployment Protection, **Standard Protection**; put the lawyer's text in place and set the terms version at `/admin/limits` (Settings, Admin, Limits and sign-ups; runbook step 11.7); the cofounder creates the first campaign link and shares it.
**Done when:** a person you do not know opens that link on a phone, joins, and reaches the feed.

[ ] **Link previews and install, checked once protection is off.** While Vercel's Deployment Protection is on, every validator below sees Vercel's login page and says nothing useful, so this can only be done after the step above. Use a real join link the cofounder made (open, not yet full) and a closed one.
1. **Facebook Sharing Debugger**, https://developers.facebook.com/tools/debug/ (it also settles WhatsApp, which reads the same tags): paste `https://ohun.ng`. **Done when:** it shows the navy and gold picture, 1200 x 630, the title "Ohun" and no warnings under "Warnings That Should Be Fixed". Paste the open join link: the picture shows the link's label. Paste the closed link: it shows the plain site picture, with no label. Press **Scrape Again** after any change: Facebook and WhatsApp keep an old preview for days otherwise.
2. **LinkedIn Post Inspector**, https://www.linkedin.com/post-inspector/ , same three links.
3. **X**: the old Card Validator is retired. Start a new post, paste the link, check the large card appears, and do not post it.
4. **A real chat.** Send the three links to yourself on WhatsApp (after step 1) and in a Telegram chat (`@WebpageBot` refreshes Telegram's copy).
5. **The page itself**: `https://ohun.ng/robots.txt` lists the sitemap and blocks only /api/, /admin/ and /auth/; `https://ohun.ng/sitemap.xml` lists exactly three addresses; view-source of `/terms` and `/privacy` contains `index, follow`, and of `/signup` and a join link contains `noindex, nofollow`.
6. **Add to Home Screen.** iPhone Safari: Share, Add to Home Screen: the icon is the gold "O" on navy and the name is "Ohun". Android Chrome: menu, Install app. It opens full screen with a navy splash. In desktop Chrome, DevTools, Application, Manifest: no errors, three icons.
7. **Browser tab icon** on desktop Chrome, Safari and Firefox: the gold "O" on navy, not a blank page icon.


## Not on this list, on purpose

Code work: orphaned-upload cleanup and a cap on unpublished uploads (ROADMAP.md, section 5), the Continue-button page for email scanners (docs/email-templates.md), rate limits on reports, blocks and problem reports (POST_BETA.md). None blocks the beta.
