# Supabase email templates: the token-hash sign-in link

Two templates are changed in Supabase so the link in the email goes to **`/auth/confirm`** (src/app/auth/confirm/route.ts), which verifies the token on the server with `verifyOtp()`. Both use `type=email`, which is one of the two types that route accepts (`email` and `magiclink`).

Why both: a person who already has an account gets the **Magic Link** email, and a person arriving for the first time gets the **Confirm signup** email. A template you forget is a sign-in that quietly goes through the old route.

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
<p><a href="{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=email">Sign in to Ohun</a></p>
<p>If the button does not work, copy this address into your browser:<br>{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=email</p>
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
<p><a href="{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=email">Finish joining Ohun</a></p>
<p>If the button does not work, copy this address into your browser:<br>{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=email</p>
<p>If you did not ask for this, ignore this email.</p>
```

The "expires in an hour" matches the default email link lifetime (Authentication, Sign In / Providers, Email, "Email OTP Expiration", 3600 seconds) and the sentence on the sign-in screen. If you change one, change the other two.

## One thing that has to line up: the Site URL

`{{ .SiteURL }}` is the project's **Site URL** (Authentication, URL Configuration). It must be the same address as `NEXT_PUBLIC_SITE_URL` for that environment, with no trailing slash:

| Project | Site URL |
|---|---|
| Production | the production address, for example `https://ohun.ng` |
| Development | `http://localhost:3000` |

The Redirect URLs list still needs the app's origin on it (docs/RUNBOOK-production.md), because the app sends `emailRedirectTo`. With these templates Supabase uses the Site URL for the link and `emailRedirectTo` is not the address in the email.

**The Vercel preview and a phone.** A project has one Site URL, so the development project's emails link to `localhost:3000`, which a phone cannot open. For the iPhone test use the stock templates (the PKCE route, `/auth/callback`, which needs the same browser; see below), or use the variant at the end of this file.

## Does this remove "open the link in the same browser"?

**Yes, for the sign-in itself.** [Certain from the code] The stock template is the PKCE flow: the browser that asked for the link keeps a secret (a code verifier) in a cookie, and `/auth/callback` needs that secret to finish, so a link opened anywhere else fails. `/auth/confirm` does not use one. It checks the token hash on the server, so the link works in whichever browser or app opens it, including Gmail's built-in browser on a phone.

What it does **not** change:

- **You end up signed in in the browser that opened the link.** If that was an in-app browser, it does not share its sign-in with Safari, so the next visit from Safari or the home screen asks for a link again. This is how every magic link works; nothing here can fix it.
- **A link works once.** An email scanner that opens links in advance (some school and company mailboxes do) can use it up before the person taps it, and they then see "That sign-in link has expired". [Likely, not seen in this app] `/auth/confirm` verifies on a plain GET, so it is exposed to that. If it happens, the fix is a page with a Continue button that does the verifying on a click. It is not built.
- **It does not remove the captcha** (docs/captcha.md) or the rate limits.

## Check it

1. Request a sign-in link for an existing account. The link in the email starts with your Site URL and contains `/auth/confirm?token_hash=`.
2. Open it in a **different browser** from the one that asked for it. You land on the feed.
3. Open the same link again. You land on `/signup` with "That sign-in link has expired".
4. Repeat with a brand-new address through a join link (docs/captcha.md first, if the captcha is on): that email is the **Confirm signup** one. It must read the same way, and signing in must finish onboarding (the profile exists afterwards).

## Variant for a development project that has to serve both localhost and a preview

Not recommended unless you need the preview's emails to open on a phone, and it needs a code change that has NOT been made: the two server actions send `emailRedirectTo: ${origin}/auth/callback`, and this variant needs `${origin}/auth/confirm`, which would break the stock templates. With that change, use `{{ .RedirectTo }}` in place of `{{ .SiteURL }}/auth/confirm` in both templates:

```html
<a href="{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=email">Sign in to Ohun</a>
```

and every origin that will request links (localhost, the preview) must be on the Redirect URLs list, or Supabase falls back to the Site URL. Ask for the code change if you want it.
