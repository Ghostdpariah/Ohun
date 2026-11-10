Read CLAUDE.md, then every file in docs/. Do NOT change any code yet. Then:
1. Verify the handoff against reality: run `git status`, `git log --oneline -15`, `ls supabase/migrations supabase/tests design/screens`, `npm ci` if node_modules is missing, and `npx tsc --noEmit`.
2. Report discrepancies between the docs and the repo (migrations present vs listed, tests, design files, stray files, uncommitted changes), and anything in docs/STATUS.md that you cannot confirm.
3. Read the three referral migrations (0016, 0017, 0018) and the schema contract, and confirm you understand the six required revisions in docs/STATUS.md.
4. Propose, as a numbered plan, how you will finish referral step 1: the revised migrations first (show them), then tests, then the app code. Ask me every question you have in one message.
Do not touch the database, do not read .env files, do not commit.
