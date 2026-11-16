# Supabase email templates: the sign-in link

Two templates are changed in Supabase so the link in the email goes to **`/auth/confirm`** (src/app/auth/confirm/route.ts), which verifies the token on the server with `verifyOtp()`. Both use `type=email`, which is one of the two types that route accepts (`email` and `magiclink`).

Why both: a person who already has an account gets the **Magic Link** email, and a person arriving for the first time gets the **Confirm signup** email. A template you forget is a sign-in that goes through Supabase's stock link instead.

## Why the link is built from `{{ .RedirectTo }}`

Both server actions that request a link (`/signup` and `/join/<slug>`) tell Supabase where the link should land: `emailRedirectTo` is `<this app's address>/auth/confirm`, where the address is `NEXT_PUBLIC_SITE_URL` of whichever environment asked (localhost, the Vercel preview, or ohun.ng). The templates below build the link from exactly that address with `{{ .RedirectTo }}`.

That is what lets **one Supabase project serve several addresses at once**. The older form, `{{ .SiteURL }}`, is the project's single Site URL, so a development project could only ever send links to one place and a phone could not use the preview. With `{{ .RedirectTo }}` a link requested on localhost points at localhost, and a link requested on the preview points at the preview.

## Where to paste them

For each Supabase project (development and production):

1. Supabase dashboard, pick the project.
2. **Authentication**, then **Email Templates** (the dashboard has also called the section **Emails**).
3. Open the **Magic Link** tab. Replace the **Subject** and the **Message body** with the ones below. Click **Save**.
4. Open the **Confirm signup** tab. Do the same.

Paste the body in the **source** or **HTML** view, not the preview. Do not retype the `{{ ... }}` parts: they are Supabase variables and a space or a smart quote breaks them.

## Magic Link

Subject:

```
Your Ohun sign-in link
```

Message body:

```html
<h2>Sign in to Ohun</h2>
<p>Tap the button to sign in. The link works once and expires in an hour.</p>
<p><a href="{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=email">Sign in to Ohun</a></p>
<p>If the button does not work, copy this address into your browser:<br>{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=email</p>
<p>If you did not ask for this, ignore this email. Nobody can sign in without the link.</p>
```

## Confirm signup

Subject:

```
Welcome to Ohun: confirm your email
```

Message body:

```html
<h2>Welcome to Ohun</h2>
<p>Tap the button to finish joining. The link works once and expires in an hour.</p>
<p><a href="{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=email">Finish joining Ohun</a></p>
<p>If the button does not work, copy this address into your browser:<br>{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=email</p>
<p>If you did not ask for this, ignore this email.</p>
```

The "expires in an hour" matches the default email link lifetime (Authentication, Sign In / Providers, Email, "Email OTP Expiration", 3600 seconds) and the sentence on the sign-in screen. If you change one, change the other two.

## Two lists that have to line up: Redirect URLs and Site URL

**Redirect URLs** (Authentication, URL Configuration) must contain the `/auth/confirm` address of **every origin that will request links**, spelled exactly as the app sends it, with no trailing slash and no query:

| Project | Redirect URLs |
|---|---|
| Development | `http://localhost:3000/auth/confirm` and `https://ohun.ng/auth/confirm` (ohun.ng runs against the development project until launch) |
| Production | `PROD-URL/auth/confirm` (for example `https://ohun.ng/auth/confirm`) |

If an address is not on the list, Supabase does not use it, and the link in the email points at the project's **Site URL** instead [Likely]. That is the first thing to check when a link goes to the wrong place. **Site URL** is therefore still worth setting, as the fallback: `http://localhost:3000` for development, `PROD-URL` for production.

`/auth/callback` entries are no longer needed. Links requested before this switch still point at `/auth/callback` and stay good for an hour, so leave those entries until an hour after the new code is deployed, then remove them.

**`emailRedirectTo` carries no query string.** The templates append `?token_hash=...` to it, so a `?` already in it would produce a link with two. This also means a `next` page cannot ride along in the email link today; the sign-in always lands on `/feed` (or on the page onboarding needs). If a post-sign-in destination is ever wanted, it has to be passed another way.

## Does this remove "open the link in the same browser"?

**Yes, for the sign-in itself.** [Certain from the code] Supabase's stock template is the PKCE flow: the browser that asked for the link keeps a secret (a code verifier) in a cookie, and finishing needs that secret, so a link opened anywhere else fails. `/auth/confirm` does not use one for these templates. It checks the token hash on the server, so the link works in whichever browser or app opens it, including Gmail's built-in browser on a phone.

What it does **not** change:

- **You end up signed in in the browser that opened the link.** If that was an in-app browser, it does not share its sign-in with Safari, so the next visit from Safari or the home screen asks for a link again. This is how every magic link works; nothing here can fix it.
- **A link works once.** An email scanner that opens links in advance (some school and company mailboxes do) can use it up before the person taps it, and they then see "That sign-in link has expired". [Likely, not seen in this app] `/auth/confirm` verifies on a plain GET, so it is exposed to that. If it happens, the fix is a page with a Continue button that does the verifying on a click. It is not built.
- **It does not remove the captcha** (docs/captcha.md) or the rate limits.

**A project whose templates have not been changed still signs people in.** `/auth/confirm` also accepts the PKCE `?code=` that the stock template sends (it was `/auth/callback`'s job), so nothing breaks while a template is waiting to be pasted. That path still needs the same browser.

## Check it

1. Request a sign-in link for an existing account **from localhost**. The link in the email starts with `http://localhost:3000/auth/confirm?token_hash=`.
2. Open it in a **different browser** from the one that asked for it. You land on the feed.
3. Open the same link again. You land on `/signup` with "That sign-in link has expired".
4. Request a link **from ohun.ng** (development project, until launch). This time it starts with `https://ohun.ng/auth/confirm`: that is the one-project-serves-both check. While Vercel's protection is on, open it in a browser that has already signed in to Vercel, or it stops at Vercel's login.
5. Repeat with a brand-new address through a join link (docs/captcha.md first, if the captcha is on): that email is the **Confirm signup** one. It must read the same way, and signing in must finish onboarding (the profile exists afterwards).
