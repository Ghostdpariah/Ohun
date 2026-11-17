# Ohun: campus music and people app

"Ohun" is a working name. A mobile-first web app for university students (first OAU, Ile-Ife, Nigeria): campus artists upload tracks, members listen, build a taste profile, and get weekly matches with people who share their taste. Closed beta first. The user is the SOLE developer. The cofounder is a "manager" in the app (creates campaign links, approves artist requests) and owns user acquisition.

Read in this order before doing anything: docs/STATUS.md, docs/DECISIONS.md, docs/SECURITY.md, docs/WORKFLOW.md, docs/ROADMAP.md, docs/POST_BETA.md. UI rules: design/README.md and design/tokens.css. If a doc contradicts the repo, trust the repo and tell the user.

## How to work with the user
- Direct and structured. Honest pushback is wanted. Lead with the uncomfortable truth. Tag claims [Certain] (hard evidence), [Likely] (strong inference), [Guessing] (filling gaps). No flattery, no filler, no "great question".
- Anything the user must do outside the code (Supabase dashboard, DNS, terminal) gets numbered, beginner-friendly steps with exact commands. Plain straight quotes in commands (curly quotes broke a commit once). The shell is zsh on macOS: a wildcard that matches nothing is an error, so name files explicitly.
- Do not over-engineer. Propose the smallest thing that works, but never trade away the security rules below.
- Never create manual chores for a solo developer if a small feature removes them.

## Before starting any phase or landing

Re-read docs/ROADMAP.md for the phase AND docs/STATUS.md for what's shipped. Specs written weeks or landings ago almost always have new interactions with code that landed since. The M4 scope was stale by six landings when we started it — the same will be true for M5, M6, and anything else sitting in ROADMAP that's older than the last commit touching its area.

Audit before executing. One hour of "what's changed since this was written" beats a week of retrofitting a half-built feature to a model that moved.

## Stack
Next.js 16 (App Router, Turbopack), React 19, TypeScript strict, Tailwind CSS v4 (CSS theme variables, no tailwind.config.js), shadcn/ui mapped to our tokens, Supabase (Postgres, Auth magic link, Storage, RLS) via @supabase/ssr, Resend SMTP (domain ohun.ng, sender on mail.ohun.ng), Cloudflare DNS, Vercel (not deployed yet). Route guards are in src/proxy.ts (Next 16 renamed middleware).
Env (in .env.local, never read or print it): NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_ANON_KEY, RATE_LIMIT_PEPPER (server only, 32+ chars), NEXT_PUBLIC_SITE_URL (required in production), NOTIFY_RECIPIENTS_KEY (server only: the key the database functions that must be the server's answer to, 0035), OAU_EMAIL_PEPPER (server only: hashes the OAU student email and nothing else, NEVER rotate or lose it).

## Hard rules (non-negotiable)
1. NEVER run anything against the Supabase project: no `supabase db push/reset/link`, no REST calls with keys, no scripts that connect. Write migrations to supabase/migrations and SHOW them before any app code that depends on them. The user reviews them (an independent reviewer reads them too) and runs them in the SQL editor.
2. Never read .env*, never print secrets, never use or ask for the service_role key. There is none in this app by design.
3. No `git push`, no force operations, no `rm -rf`. Commits only when asked. Never commit .env*.
4. After writing code, list every table, column, function, policy and storage rule it uses and the migration that creates each one. A column used without a migration is a bug (this broke the app once: display_name_set). Update src/lib/schema-contract.ts only AFTER the user confirms the migration is applied.
5. Two import boundaries the compiler cannot see, in opposite directions. (a) Server-only code (next/headers, supabase/server, "server-only") must never be imported, directly or transitively, by a "use client" file. (b) A "use server" file must export ONLY async functions — a type guard, a const, a class or any other synchronous export is a build error, because every export becomes a callable endpoint; `export type` is erased before the bundler looks and is fine. Neither direction is visible to `npx tsc --noEmit`; only `npm run build` catches (b). Shared constants, types and guards live in small shared modules (`src/lib/<domain>/constants.ts`). See docs/SECURITY.md lessons 5 and 9.
6. Nothing verifies identity, current enrolment or age. The only check is a code sent to an @student.oauife.edu.ng address, and a badge may say only that: the OAU verified badge, tappable, reads "Verified with an @student.oauife.edu.ng email. It doesn't confirm identity or age." Members are "Invited members". Never write "verified student", "real", "confirmed" or "checked" about a person, and never imply the badge means more.

Everything else is in docs/SECURITY.md. Read it before touching SQL.

## Commands
- `npm run dev` (the user runs it)
- `npx tsc --noEmit` — fast feedback while iterating, and must stay clean. NOT the gate: it sees types, not bundler rules (hard rule 5b).
- `npm run check:schema` prints SQL for the user to paste into the SQL editor; "No rows returned" means code and database agree
- `npm run build` — the gate. It runs TypeScript itself, so it subsumes tsc, and it is the only check that sees the "use server" and "use client" boundaries. Run it before telling the user a landing is clean.
- Tests are pgTAP files in supabase/tests; the user runs them in the SQL editor (see docs/WORKFLOW.md)

## Design
The theme follows the device by default (System); dark mode is [data-theme="dark"]; Light/Dark/System are chosen in Settings, and a stored choice always wins. Use semantic tokens only, never raw hex in components. `--accent-fill` (gold) is background-only, always with `--on-accent` text; gold as TEXT uses `--accent-text` (blue in light, gold in dark). 390px mobile-first; on wide screens the app is a centered column of max 480px. Minimum touch target 44px. Screens: design/screens/*.html (reference only: rebuild as components, do not copy inline styles). If a screen is missing, ask.
