# Runbook: from nothing to a working production Ohun

Every step to stand Ohun up for real, in order, for the person doing it (you, with a terminal and a browser). It is written to be followed without remembering anything from the conversations that produced it.

**Rules that hold throughout**

- Environment variables are given by NAME only. Never paste a key, a secret, a password or a token into chat, into a file in the repository, or into a screenshot. Values go from the service that shows them straight into the service that needs them.
- There is no `service_role` key in this app and nobody should create a use for one. If any step ever seems to need it, stop and ask.
- Nothing here is run against the development project by mistake: every Supabase step says which project. Keep the two projects in two browser tabs with the project name visible.
- Cloudflare edits DNS. WhoGoHost is only the registrar: nameservers and renewal. Never edit a DNS record at WhoGoHost.

## READ FIRST: ohun.ng is not production yet

As of 2026-11-16 the Vercel project, the domain `ohun.ng` (and `www.ohun.ng`, which redirects to it), the Cloudflare records and the Vercel environment variables all exist, **but ohun.ng runs against the DEVELOPMENT Supabase project and sits behind Vercel's login** (Deployment Protection = All Deployments). Everything on it is development data. Do not mistake the current setup for a launch.

**Launch is a switch, not a build.** When every gate below has passed:

1. Change Vercel's **Production** variables from the development values to the production Supabase project's: `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY`, plus a new `RESEND_API_KEY` (the `ohun-production` key) and a new `RATE_LIMIT_PEPPER`. `NEXT_PUBLIC_SITE_URL` stays `https://ohun.ng`; `NEXT_PUBLIC_TURNSTILE_SITE_KEY` stays if the one Turnstile widget serves both projects. Then **Redeploy**: the `NEXT_PUBLIC_` values are baked in at build time.
2. Remove the protection (Settings, Deployment Protection, **Standard Protection**), last.

Until step 1, the people on the site are on the development database, and the first thing a real launch does is start again on an empty production one: everyone, including you, signs up again.

**Vercel traps** (found setting it up): the variables live under **Settings, Environments, Production** in the current UI. Pasting a `.env` file imports every variable as **Config** whatever type you chose, so `RESEND_API_KEY` and `RATE_LIMIT_PEPPER` must be deleted and re-added one by one as **Secret**. **Duplicate names keep the first one** pasted, so a stale value earlier in the paste silently wins. Check **`NEXT_PUBLIC_SITE_URL`** above all: a `localhost` value that came in with a paste is what put localhost links in the emails. It must read `https://ohun.ng`, with no trailing slash.

## Gates: nothing goes to production until these have happened

These are not decisions. STATUS.md says production waits for them.

1. The M5 browser pass (reports, takedowns, suspension, blocks) and the M6 pass (events, chart), plus the iPhone checks, have passed.
2. The Terms and Privacy text has been read by a Nigerian lawyer and replaced (content/terms.md, content/privacy.md). Until then both pages carry the Draft banner.
3. Migrations 0001 to 0031 apply cleanly to a scratch project (step 3 on a throwaway project is a good rehearsal), and 0032 has been reviewed, applied to development and tested there.
4. The Cloudflare Turnstile widgets, the email templates and the captcha switch have been tried on development (docs/captcha.md, docs/email-templates.md).

## Decide first

Each of these changes a step below. Decide, write the answer down, then start. None is decided here.

1. **The production address.** `ohun.ng` itself, or a subdomain such as `app.ohun.ng`. Below it is written `PROD-URL` (with `https://`, no trailing slash), and it must be the same everywhere it appears.
2. **The Supabase region.** Step 2 gives a recommendation and the reasoning. Assume it cannot be changed later.
3. **Who owns each account.** Supabase, Vercel, Cloudflare, Resend and WhoGoHost each need an owner and a second person who can get in. Turn on two-factor sign-in on all five.
4. **Plans.** DECISIONS.md says production needs Supabase Pro (the free plan pauses an idle project) and Vercel Pro (Hobby is non-commercial), and Resend above its free 100 emails a day for the launch month. Confirm that, and who pays.
5. **The sender address** for sign-in and notification email (the same as development, or a different one on `mail.ohun.ng`), and whether to publish a DMARC record, starting at "report only", and which mailbox receives the reports.
6. **A contact mailbox.** Used as `APPLICATIONS_NOTIFY_EMAIL`, as the address the artist emails reply to, and on the privacy page, which today says a contact address has not been set up.
7. **Who the first admin is** (the email address they sign in with) and **who the first manager is** (the cofounder's).
8. **How many sign-in emails an hour** Supabase may send (step 7). The default with a custom sender is low.
9. **The campus limits at launch.** The defaults are 600 members and 150 joins a day; they are changed at `/admin/limits` (Settings, Admin, Limits and sign-ups; admin only).
10. **Backups.** Whether to pay for point-in-time recovery on top of the daily backups Pro includes.

## 1. Before anything: accounts and safety

1. Sign in to each of the five services and turn on two-factor authentication.
2. Put the Supabase database password, once you have it, in a password manager. It is shown once.
3. Open the repository on the machine you will run commands from, on `main`, with `git status --short` clean.

## 2. Create the production Supabase project

1. Supabase dashboard, **New project**, in the organisation that will pay.
2. Name: `ohun-production`.
3. **Region.** Supabase has no African region (Cape Town and the Middle East are not offered). **Recommended: West Europe (London), `eu-west-2`.** Why: the submarine cables that serve Lagos land in Europe, so a European region is normally nearer than the US or Asia. Frankfurt (`eu-central-1`) and Paris (`eu-west-3`) are the alternatives. [Likely, not measured from Lagos: nothing here has been timed on a Nigerian connection.] Whatever you choose, step 9 puts the Vercel functions in the matching place, because the app talks to the database from there on every page.
4. Database password: let the dashboard generate one, save it in the password manager.
5. Create the project and wait for it to be ready.
6. **Plan.** Upgrade the organisation to Pro before launch, so the project does not pause when idle.
7. Open **Project Settings, API** (or **API Keys**). Note where the **Project URL** and the **anon / publishable** key are shown. You will copy them into Vercel in step 9. Do not copy or look for anything called `service_role` or a secret key.
8. On the same page, **Exposed schemas** (Data API settings) must be exactly `public` and `graphql_public`. If `private` is listed, remove it. The block-privacy helpers live there and are only safe while it is not exposed (SECURITY.md).

## 3. Apply the migrations, 0001 to 0031, in order

Run them one at a time, in this order, each in its own **new** SQL editor tab, in the **production** project. 0021 and 0025 to 0031 are wrapped in `begin;` and `commit;`; the others are not and run as they are.

For each file:

```bash
pbcopy < supabase/migrations/NNNN_name.sql
```

then a new tab in the SQL editor, paste, Run. If a dialog warns about destructive operations, continue. If it warns about tables without RLS, choose "Run and enable RLS" only for a file that itself enables RLS. 0030 is about 2,600 lines and takes a while: do not leave the tab until it finishes.

If a file fails: type `rollback;` in a new tab before anything else, tell whoever is helping which file and the exact message, and do not skip to the next file.

Before **0017**, run this once (it only reads). On a brand-new project it must return **zero rows**, and then both 0017 and 0018 apply as they are (the longer explanation is in STATUS.md, "the 42P13 risk"):

```sql
select p.proname, pg_get_function_identity_arguments(p.oid) as args, pg_get_function_result(p.oid) as result
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname in ('redeem_referral', 'accept_terms', 'create_campaign_link', 'set_link_active', 'set_link_cap', 'list_links')
 order by p.proname;
```

The order:

```
0001_profiles_invites            0017_referral_join
0002_redeem_invite               0018_referral_counts
0003_signup_rate_limit           0019_current_terms_version
0004_default_privileges          0020_rate_limit_buckets
0005_defer_invites_used_by_fk    0021_intents_vocabulary
0006_profile_taste               0022_profile_photos
0007_display_name_set            0023_backfill_profile_photos
0008_pinned_song_source          0024_artist_applications
0009_artists_tracks              0025_decide_application_email
0010_storage_buckets             0026_drop_published_track_limit
0011_saved_tracks_follows        0027_matching
0012_track_plays                 0028_ambient_music
0013_avatars                     0029_blocks
0014_artist_follower_count       0030_reports_takedowns_suspension
0015_artist_photo_path           0031_chart_and_events
0016_referral_links
```

Then **0032 and any later file, only if it has been reviewed and applied to development first.** At the time of writing 0032 is applied to development only and passes its tests there (test 19, and test 07 re-run). Deploy the app commit that stops selecting `profiles.photo_path` and `photo_visibility` (321238c) BEFORE applying it to production, or every page that reads a profile fails.

**Where the later files stand (2026-11-27).** 0032 to 0038 are all applied to the **development** project only. None of them is applied to production. When their turn comes, apply them in numeric order, each in its own new tab, each after review:

```
0032_cleanup_and_cron            0036_export_and_delete_account
0033_song_search_bucket          0037_oau_verification_and_about_you
0034_delete_campaign_link        0038_report_bucket_and_beta_numbers
0035_notification_recipients
```

0038 specifically (applied to development 2026-11-27; test 25 passes there, and tests 11, 20 and 24 were re-run after it and pass):

- It must come **after 0037**. It is wrapped in `begin;` and `commit;`, re-creates `check_rate_limit()` with the nine-bucket list (the eight from 0037 plus `report`) and re-creates the CHECK `signup_attempts_bucket_known` (looked up in the catalog, dropped and re-added). Running 0037 after it would put the eight-bucket list back and the report limit would stop working.
- It adds the function `beta_numbers(date, date)` for managers and admins, and the error code P0076 `invalid_range`. It adds no table and no column, so `npm run check:schema` is unchanged by it.
- It needs no new environment variable and no dashboard step.
- The app works without it: reports are simply not limited (the limiter logs the refused bucket and lets the report through), and /admin/numbers says it is not set up yet. So there is no deploy-order trap in either direction.
- To check it landed, in the production SQL editor (both only read):

```sql
select pg_get_constraintdef(oid) from pg_constraint where conname = 'signup_attempts_bucket_known';
select to_regprocedure('public.beta_numbers(date, date)');
```

The first must list `report` among nine names; the second must return `beta_numbers(date,date)`.

Do **not** run the pgTAP test files on production. They create fixture members and tracks; they are for development.

## 4. Seed, then check the database matches the code

1. Run `supabase/seed.sql` (same way). It prints five bootstrap invite codes. Keep them private; they are how the first admin gets in (step 11).
2. In the repository: `npm run check:schema`. Copy the SQL it prints into a new SQL editor tab in the production project and run it. **"No rows returned" means the code and the database agree.** Anything else is a missing column: stop.

## 5. Storage buckets

The three buckets are created by migrations 0010 and 0013, so there is nothing to click. Check them:

```sql
select id, public, file_size_limit, allowed_mime_types from storage.buckets order by id;
```

Expected, exactly:

| id | public | file_size_limit | allowed_mime_types |
|---|---|---|---|
| audio | false | 10485760 | audio/mpeg, audio/mp4 |
| avatars | false | 1048576 | image/webp |
| covers | true | 1048576 | image/webp |

Do not create buckets by hand, change a bucket's public setting, or add storage policies in the dashboard.

## 6. Resend

Resend is its own account, separate from the Supabase one.

1. Resend dashboard, **Domains**: the sending domain (`mail.ohun.ng`) must show **Verified**. It is shared with development, so it already is. If it is not, the records Resend lists are added in **Cloudflare** (step 10), never at WhoGoHost.
2. **API Keys**, create a key named `ohun-production`. Copy it once. It goes in two places and nowhere else: Supabase's custom email settings (step 7) and the Vercel variable `RESEND_API_KEY` (step 9).
3. If the free 100 emails a day is not enough for launch week, upgrade (decide first, item 4).

## 7. Supabase Auth settings (production project)

1. **Authentication, URL Configuration.**
   - **Redirect URLs:** add `PROD-URL/auth/confirm`, spelled exactly as the app sends it (no trailing slash). The email templates build their link from the address the app asked for (`{{ .RedirectTo }}`, which is `NEXT_PUBLIC_SITE_URL` plus `/auth/confirm`), so this entry is what makes the link point at the right place. It must therefore be the same address as `NEXT_PUBLIC_SITE_URL` in step 9. A fresh production project needs no `/auth/callback` entry. Remove any localhost entries from this project.
   - **Site URL:** `PROD-URL`. With the `{{ .RedirectTo }}` templates it is only the fallback Supabase uses if a redirect address is not on the list above, but set it anyway.
2. **Authentication, Providers.** Email is on. Every other provider is off. Anonymous sign-ins are off. **Allow new users to sign up is on** (joining creates the account). Leave **Confirm email** on.
3. **Authentication, Email Templates.** Paste the two token-hash templates from docs/email-templates.md into **Magic Link** and **Confirm signup**. Both subjects and bodies. They use `{{ .RedirectTo }}`, not `{{ .SiteURL }}`.
4. **Project Settings, Authentication, SMTP settings** (the dashboard has also placed it under Authentication, Emails). Turn on **custom SMTP** with Resend:
   - Host `smtp.resend.com`, port `465`.
   - Username `resend`.
   - Password: the `ohun-production` API key from step 6.
   - Sender email and name: the address decided in "Decide first", item 5, on `mail.ohun.ng`, and the name `Ohun`.
5. **Captcha.** Authentication, Attack Protection (also called Bot and Abuse Protection): turn on **Enable CAPTCHA protection**, provider **Cloudflare Turnstile**, and paste the **secret** of the Turnstile widget `ohun` (its hostnames already include `ohun.ng`; the one widget serves both Supabase projects), or of a second widget if you decided to separate them (docs/captcha.md).
6. **Rate limits** (Authentication, Rate Limits). Set the emails-per-hour limit to the number decided in "Decide first", item 8. Leave the minimum interval between a person's requests at 60 seconds; the sign-in screen tells people to wait a minute. Leave the email link lifetime at 3600 seconds; the screens and the templates say an hour.

## 8. Cloudflare Turnstile (production)

The widget `ohun` already exists (hostnames `ohun.ng` and `localhost`, Managed). Nothing to create unless you chose a separate production widget (docs/captcha.md, step 1): then its hostname is `ohun.ng` only. Its **site key** is `NEXT_PUBLIC_TURNSTILE_SITE_KEY` in Vercel and its **secret** goes in the production Supabase project as in step 7.5. Never put the secret in Vercel.

## 9. Vercel (production)

If the project already exists from the preview setup, use it.

1. **Settings, Git:** the production branch is `main`.
2. **Settings, Functions, Function Region:** set it to the region next to the Supabase region from step 2 (London, `lhr1`, for `eu-west-2`; Frankfurt, `fra1`, for `eu-central-1`; Paris, `cdg1`, for `eu-west-3`). Without this the default region is on the US east coast, and every page that reads the database crosses the Atlantic twice. [Likely: check the setting rather than trusting the default.]
3. **Settings, Environments, Production** (the page the variables live on in Vercel's current UI). The variables already exist from the development-database setup; at launch you **change values** (see "READ FIRST"), you do not start again. Add each of these for **Production** only if one is missing. Names only here; copy the values from the place named.

   **Add them one at a time, not by pasting a `.env`.** A paste imports everything as Config whatever type you choose, and a name that appears twice keeps the first one. If you do paste, afterwards open every row: check the type, and read `NEXT_PUBLIC_SITE_URL` twice.

| Name | Where the value comes from | Type |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | production Supabase, Project Settings, API, Project URL | plain |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | the same page, the anon / publishable key (never a secret or `service_role` key) | plain |
| `NEXT_PUBLIC_SITE_URL` | `PROD-URL` | plain |
| `NEXT_PUBLIC_TURNSTILE_SITE_KEY` | the production widget's site key (step 8) | plain |
| `RATE_LIMIT_PEPPER` | a new one: run `openssl rand -hex 32` and paste the output. Never reuse development's | Secret |
| `RESEND_API_KEY` | the `ohun-production` key (step 6) | Secret |
| `EMAIL_FROM` | the sender address chosen in "Decide first" | plain |
| `APPLICATIONS_NOTIFY_EMAIL` | the contact mailbox chosen in "Decide first". Since 0035 it is the fallback for the application and report emails and the reply-to on the owner emails | plain |
| `OAU_EMAIL_PEPPER` | a new one for the production project: run `openssl rand -hex 32`. **Never rotate it and never lose it** (it makes one student email verify one account; a new value would let every verified student verify again with another account). Keep a copy in a password manager. Used for the student email hash and nothing else. If production starts with the development database's verified emails copied across, it must be the SAME value | Secret |
| `NOTIFY_RECIPIENTS_KEY` | a new one: run `openssl rand -hex 32` and paste the output. Then store its SHA-256 hash in the production database (docs/PRE-BETA.md, 6f). Never reuse development's | Secret |
| `NEXT_PUBLIC_SENTRY_DSN` | optional: the Sentry project's DSN (docs/sentry.md). Leave it out and no error monitoring loads | plain |

4. **Settings, Domains:** already done for `ohun.ng` (with `www.ohun.ng` redirecting to it). For any other host, add it, do the DNS records Vercel shows in step 10, then come back and wait for the green tick.
5. **Settings, Deployment Protection.** Today it is **All Deployments** with Vercel Authentication, which is why ohun.ng asks for a Vercel login. At launch change it to **Standard Protection** so the production domain is public. Do this last, after step 3's values are switched, at go-live.
6. Deploy: push to `main` (you do the push), or **Deployments, Redeploy** on the latest production deployment. NEXT_PUBLIC values are baked in at build time, so every change to one needs a redeploy.

## 10. DNS in Cloudflare

All of this in Cloudflare, **DNS, Records** for `ohun.ng`. Nothing at WhoGoHost. WhoGoHost must keep pointing the domain's nameservers at Cloudflare; Cloudflare shows the domain as **Active** when it does.

1. **The app.** Add exactly the record Vercel showed in step 9.4. It is usually an `A` record for the apex (`ohun.ng`) or a `CNAME` for a subdomain pointing at Vercel's target. [Likely: use the values Vercel displays, not any remembered ones.] Set **Proxy status** to **DNS only** (grey cloud), not proxied. Vercel issues the certificate itself.
2. **Email.** The records for `mail.ohun.ng` are the ones Resend lists on its Domains page: an `MX` record and a `TXT` (SPF) for the sending subdomain, and a `TXT` DKIM record named `resend._domainkey.mail`. Copy them exactly. In Cloudflare, the Name box takes the name with `ohun.ng` left off. They are already there if development uses the same domain. All of them are **DNS only**.
3. **DMARC** (if decided): a `TXT` record named `_dmarc` with value `v=DMARC1; p=none; rua=mailto:THE-REPORT-MAILBOX`. `p=none` only reports and blocks nothing.
4. **Turnstile** needs no DNS record.

## 11. Create the first admin

Nothing in the app promotes the first user. This is the only manual promotion.

1. Open `PROD-URL/signup`, choose **I have an invite code**, enter one of the five codes from step 4, and the first admin's email address. Complete the security check and send the link.
2. Open the email on the device you will use. Accept the Terms. Enter a display name. You are now a member.
3. In the production SQL editor, promote the account (put the real address in place of the placeholder, in the editor only):

```sql
update public.profiles
   set is_admin = true
 where id = (select id from auth.users where email = 'THE-FIRST-ADMIN-EMAIL');
```

4. Then hand the bootstrap codes to the admin, so they are not unowned:

```sql
update public.invites
   set created_by = (select id from public.profiles where is_admin limit 1)
 where is_bootstrap and created_by is null;
```

5. Sign out and in again. **Settings** now shows the admin rows. At `/admin/team` add the first manager by their email (they must have joined first).
6. At `/admin/limits` set the campus limits decided in "Decide first", item 9, then at `/admin/links` create the first campaign link.
7. Admin-only: at `/admin/limits`, **set the terms version** only when the lawyer's text is in place (gate 2).

## 12. Post-deploy checks

Technical, in the production project's SQL editor:

```sql
-- every table in public has RLS on: expect no rows
select schemaname, tablename from pg_tables
 where schemaname = 'public' and not rowsecurity;
```

```sql
-- the terms setting exists: expect one value, not an error
select public.current_terms_version();
```

On the live site, from a phone on mobile data, signed out:

1. `PROD-URL` loads over https with no certificate warning, and `www` (if used) goes to it.
2. `/terms` and `/privacy` load without signing in.
3. `/signup` shows the security check, and the button is off until it finishes.
4. Request a link for the admin account. The email arrives from the chosen sender and does not land in spam (open it, "Show original" in Gmail: SPF, DKIM and DMARC should read PASS).
5. Open the link in a **different** browser from the one that asked. You land signed in (this is what the token-hash template buys: docs/email-templates.md). Open it a second time: "That sign-in link has expired".

Signed in:

6. The feed loads. Upload a track as an artist (approve one at `/admin/artist-requests` first), cover and audio. Play it on the phone. Plays continue with the screen locked.
7. Create a campaign link at `/admin/links`. Open it in a private window on another phone: the join page appears with both consent boxes; joining works and the new member lands on `/accept-terms`.
8. As a second member: the matches screen, the music band (it plays, or shows "Tap to play"), a hi, a block, a report. As the manager: the report appears at `/admin/reports`.
9. The next morning, in the SQL editor: `select name, detail, count(*) from public.app_events group by name, detail order by 1, 2;` returns rows, and the first Monday after launch `/chart` shows "The first chart drops Monday" and then a chart.
10. Vercel, **Logs**: no repeated errors. Supabase, **Logs**: no repeated auth or database errors. Resend, **Emails**: the test sends delivered.

Backups: Supabase, **Database, Backups**: a daily backup is listed, and the retention is what you expected (point-in-time recovery only if you bought it).

## 13. Domain renewal (do this once, now, and again every year)

An expired domain takes the whole product offline and sign-in emails with it.

1. Sign in to **WhoGoHost**, open the domain `ohun.ng`, and read the **expiry date**. Put it in a calendar with a reminder 60 days before and another 14 days before.
2. Turn on **auto-renew** for the domain, and check that the payment method on file will still be valid on that date.
3. Check that the registrar's contact email is one you read: renewal notices go there.
4. While there, check the nameservers are still the two Cloudflare gave you, and leave them alone. Do not add DNS records there; it has no effect once the nameservers point to Cloudflare.
5. In **Cloudflare**, the domain's status is **Active**.

## 14. After launch

- The 12-month deletion of old plays, taps and events is a manual query, docs/queries/delete-old-rows.sql. Nothing is old enough for a year.
- The sign-in attempt counters are cleaned nightly once 0032's job is applied (check with `select jobname, schedule from cron.job;` in the SQL editor).
- Anything that goes wrong in a migration after launch is fixed with a NEW numbered file, never by editing an applied one.
