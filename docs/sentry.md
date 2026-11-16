# Sentry: error monitoring

What it does: when the app crashes, in the browser or on the server, a report goes to Sentry so you hear about it before a member tells you. It is **off unless `NEXT_PUBLIC_SENTRY_DSN` is set**: with it unset, no Sentry code is loaded and nothing is sent.

What goes in a report: what failed and where, the browser type and the app version (the git commit). What never does: no session replay, no performance tracing, no IP address or cookies (`sendDefaultPii` is off), and before anything leaves, every event and every breadcrumb is rewritten to remove email addresses, phone numbers, @handles, request headers and bodies, and everything after a `?` in a web address; console output is dropped. The rules are in `src/lib/monitoring/scrub.ts`. content/privacy.md says so.

What it does not do yet: **readable stack traces.** The code that reaches Sentry is minified, so an error shows a line in a compiled file and not in the source. Fixing that means uploading source maps at build time, which needs a Sentry auth token as a build variable. It is not set up; ask for it when the first real error is hard to read.

## 1. Create the free project

1. Go to sentry.io and create an account. Choose the free (Developer) plan.
2. Create an organisation if it asks, then **Create Project**.
3. Platform: **Next.js**. Project name: `ohun`. Alert frequency: leave the default. Create it.
4. Sentry then shows setup instructions with a code sample. **Do not run its wizard and do not copy its code**: the app is already set up. Skip the wizard.
5. Find the DSN: **Settings, Projects, ohun, Client Keys (DSN)**. Copy the one that starts `https://`. A DSN is not a secret (it is delivered to every browser by design), but it identifies your project, so keep it out of chat anyway and out of the repository.

## 2. Where the DSN goes (names only)

| Where | Name | Value |
|---|---|---|
| `.env.local` (your machine) | `NEXT_PUBLIC_SENTRY_DSN` | the DSN. Restart `npm run dev` after adding it. **Sentry stays OFF under `npm run dev` even with the DSN set**, so local errors do not fill the real issue list; add `SENTRY_DEV=1` to `.env.local` (or run `SENTRY_DEV=1 npm run dev`) only when you want to try it locally. A production build (`npm run build`, Vercel, and a local `next start`) is on whenever the DSN is set |
| Vercel, **Preview** | `NEXT_PUBLIC_SENTRY_DSN` | the same DSN (or a second project's, if you want previews kept apart) |
| Vercel, **Production** | `NEXT_PUBLIC_SENTRY_DSN` | the same DSN |

Also add the line `NEXT_PUBLIC_SENTRY_DSN=` to `.env.example` by hand (it is an env file, so it is not edited for you). The value is baked in at build time: after changing it in Vercel, use **Redeploy**.

Leave it unset anywhere you do not want reports from, such as your own laptop while you are breaking things on purpose.

## 3. An email for every new issue

1. In Sentry: **Alerts**, then **Create Alert**.
2. Choose **Issues**, then the project `ohun`.
3. Set the condition to **A new issue is created**. Leave the filter empty.
4. Action: **Send a notification to** the team or a member, by **email**. Pick yourself and the cofounder.
5. Name it `New issue in Ohun` and save.

Sentry also creates a default alert for new projects (it emails you about high-priority issues). The rule above is the plain one: every new kind of error, once, with no limit on how minor it is. If it is too noisy once members arrive, change it to high priority.

## 4. Check it works

1. With the DSN in `.env.local` and the dev server restarted, open any page, then in the browser's console run: `throw new Error("sentry test")`.
2. In Sentry, **Issues**: a new issue "sentry test" appears within a minute, with no email address, no query string and no user in it. The email alert arrives.
3. Remove nothing: that issue can simply be marked resolved.

## 5. Failures the app catches on purpose

An uncaught error reaches Sentry by itself. A few failures are caught and shown as a polite line instead, and those are reported by hand with `reportClientFailure()` (src/lib/monitoring/report.ts): off with the DSN, never carrying what the person typed, at most five a page view.

**"Pinned-song search failed"** (the iTunes search on /profile, src/components/profile/song-search.tsx). Search for it in Issues, then read the tags:

| Tag or field | Values |
|---|---|
| `failure_class` | `timeout` (our 8 s abort), `network` (the browser got no readable response), `http` (a status came back; see `http_status`), `parse` (a 2xx whose body was not JSON), `unexpected` (a bug in the file) |
| `http_status` | only for `http`; 403 and 429 are the "search is busy" case |
| `browser`, `os` | a family name only ("Safari", "Opera Mini", "Instagram in-app"; "iOS", "Android"). No version, no device. They are tags because the scrub removes the User-Agent header |
| `fallback` | only on a `network` or `timeout` failure: whether the server fallback rescued the search: `ok`, `busy` (the app's own allowance or Apple's), `failed`, or `aborted` (the person kept typing). Read `network` + `ok` against `network` + `failed` to see whether the fallback is worth having. `failure_class=server` is the app's own route failing when it was asked first |
| `elapsed_ms` (extra) | how long the request ran. Near zero means the browser refused it; a few seconds means a connection that went nowhere; about 8000 is the timeout |
| `online` (extra) | `navigator.onLine` |

In development the same class is printed under the error line (never in a production build).

