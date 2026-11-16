# Captcha: Cloudflare Turnstile through Supabase Auth

What it does: every request for a sign-in link (the invite-code sign-up and the sign-in on `/signup`, and the join on `/join/<slug>`) carries a one-use Turnstile token. The app passes it to Supabase as `captchaToken`; **Supabase** checks it with Cloudflare using the secret key you give it. The app never holds the secret.

Two things follow, and both matter:

- **The app can only make sure a token is SENT. Supabase's switch is what makes a missing or false one FAIL.** With "Enable CAPTCHA protection" off in Supabase, the form still shows the widget and still works, and protects nothing. Step 3 is not optional.
- **Production fails closed.** With no site key the form says "the security check is not set up", the button stays off, and the server action refuses to request a link without a token. Development without a site key skips the widget, so you can still sign in locally.

`NODE_ENV` is `production` on a Vercel preview too, so a preview needs the site key as well.

> **What was actually set up (2026-11-16):** ONE widget, `ohun`, hostnames `ohun.ng` and `localhost`, Managed. Its secret is in the development Supabase project; its site key is in Vercel and `.env.local`. A Turnstile secret belongs to the widget, not to a Supabase project, so at launch the same secret goes into the production project too. The two-widget layout below is the more careful one (Cloudflare advises that a production widget not allow local addresses, and two widgets keep a leaked development secret away from production); use it if you want that separation, otherwise skip to step 3.

## 1. Create two widgets in Cloudflare

Two, because Cloudflare advises that a production widget not allow local addresses, and because you have two Supabase projects (development and production), each of which needs its own secret.

Cloudflare, not WhoGoHost. Sign in to the Cloudflare dashboard, open **Turnstile** in the left menu, click **Add widget**, and fill in:

| | Widget 1: development and preview | Widget 2: production |
|---|---|---|
| Widget name | `Ohun dev and preview` | `Ohun production` |
| Hostname management | `localhost` and your Vercel preview host, for example `ohun-git-preview-YOUR-SLUG.vercel.app` (add each one) | `ohun.ng` (subdomains such as `www.ohun.ng` are covered by it [Likely, not tested]) |
| Widget mode | **Managed** | **Managed** |

Click **Create**. The next screen shows a **Site key** and a **Secret key** for each widget. Copy both somewhere private. The site key is public. The secret key is not: never paste it into chat, into the code, or into Vercel.

Do not add `vercel.app` on its own: that would allow every site on Vercel to use your widget.

## 2. Put the site key in the app (names only)

| Where | Name | Value |
|---|---|---|
| `.env.local` (your machine) | `NEXT_PUBLIC_TURNSTILE_SITE_KEY` | widget 1's site key. Optional: leave it out and the widget is skipped in development |
| Vercel, **Preview** only | `NEXT_PUBLIC_TURNSTILE_SITE_KEY` | widget 1's site key |
| Vercel, **Production** | `NEXT_PUBLIC_TURNSTILE_SITE_KEY` | widget 2's site key |

Also add the line `NEXT_PUBLIC_TURNSTILE_SITE_KEY=` to `.env.example` so the next person knows it exists (I cannot edit that file).

The value is inlined when the app is built, so after changing it in Vercel use **Redeploy** so the build runs again. Restart `npm run dev` after changing `.env.local`.

## 3. Put the secret key in Supabase

Do this for **each** Supabase project, with the matching widget's secret: development with widget 1, production with widget 2.

1. Supabase dashboard, pick the project.
2. **Authentication**, then **Attack Protection** (the dashboard has also called it "Bot and Abuse Protection"). The Supabase docs name it Settings, Authentication, Bot and Abuse Protection.
3. Turn on **Enable CAPTCHA protection**.
4. Provider: **Cloudflare Turnstile**.
5. Paste the **Secret key** of the right widget. Click **Save**.

## 4. Check it

1. `npm run build` and `npm run dev` as usual. Open `/signup`: the check appears above the button, and the button is off until it finishes.
2. Request a link. It arrives. Open it in any browser (docs/email-templates.md says what that needs: the RedirectTo templates in the project).
3. Do the same on a `/join/<slug>` page.
4. On the Vercel preview, as above. If the widget shows an error there, the preview host is not in widget 1's hostname list.

## If it does not work

- **"The security check did not load":** the browser could not reach `challenges.cloudflare.com` (an ad blocker, a school network), or the site key is wrong. Reload; try another network.
- **"The security check did not go through" after sending:** Supabase refused the token. The usual causes are the hostname missing from the widget, a secret from the wrong widget in the Supabase project (the development secret with the production site key, or the reverse), or a token older than five minutes.
- **"Complete the security check first":** the form was sent with no token. It should not be possible with the button off; reload and try again.
- **"The security check is not set up":** `NEXT_PUBLIC_TURNSTILE_SITE_KEY` is missing from the build you are looking at. Set it, then redeploy.

## Testing without a real widget

Cloudflare publishes keys that always pass. Site key `1x00000000000000000000AA` with secret `1x0000000000000000000000000000000AA` accepts any token, on any domain including localhost, and the secret `2x0000000000000000000000000000000AA` always refuses. They are public test values, not secrets, and the pair that always passes protects nothing: use it only on a development project, never on production.

## What Cloudflare sees

When the form loads, Cloudflare sees the visitor's browser and IP address, which is why content/privacy.md says so. Turnstile is free.
