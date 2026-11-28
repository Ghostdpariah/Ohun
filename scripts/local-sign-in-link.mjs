#!/usr/bin/env node
//
// Makes a fresh invite-code member on the LOCAL Supabase stack and prints the sign-in link
// from the local inbox (Mailpit). For trying the real email-link flow, /auth/confirm and the
// screens behind it, without Turnstile, a real inbox or the real project.
//
//   node scripts/local-sign-in-link.mjs tester1@student.oauife.edu.ng
//   node scripts/local-sign-in-link.mjs tester2@student.oauife.edu.ng http://localhost:3100
//
// The second argument is where the app is running (default http://localhost:3000) and has to
// be in [auth] additional_redirect_urls in supabase/config.toml as <that>/auth/confirm.
//
// The member it makes has an invite and no consent record, so after the link they land on
// /accept-terms, exactly like an invite-code member in production.
//
// LOCAL ONLY. It asks `supabase status` for the address and the public demo key of the local
// stack, refuses to continue unless that address is 127.0.0.1, and puts the invite into the
// local database container with `docker exec`. It reads no .env file and has no way to reach
// the hosted project.

import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { createClient } from "@supabase/supabase-js";

const email = process.argv[2];
const site = (process.argv[3] ?? "http://localhost:3000").replace(/\/$/, "");

if (!email || !/^[^\s@']+@[^\s@']+\.[^\s@']+$/.test(email)) {
  console.error("Usage: node scripts/local-sign-in-link.mjs <email> [app address]");
  process.exit(2);
}

function fail(message) {
  console.error(message);
  process.exit(1);
}

let statusText;
try {
  statusText = execFileSync("supabase", ["status", "-o", "env"], {
    encoding: "utf8",
    stdio: ["ignore", "pipe", "ignore"],
  });
} catch {
  fail("The local stack is not running. Open Docker Desktop, then run: supabase start");
}

const status = {};
for (const line of statusText.split("\n")) {
  const match = line.match(/^([A-Z_]+)="?(.*?)"?$/);
  if (match) status[match[1]] = match[2];
}

const api = status.API_URL;
const anonKey = status.ANON_KEY;
const mailpit = status.MAILPIT_URL ?? status.INBUCKET_URL;

if (!api || !api.startsWith("http://127.0.0.1:") || !anonKey) {
  fail("`supabase status` did not report a local 127.0.0.1 stack. Nothing was done.");
}
if (!mailpit) {
  fail("The local mail inbox is off. Set [inbucket] enabled = true in supabase/config.toml and restart.");
}

const projectId = readFileSync("supabase/config.toml", "utf8").match(/^project_id\s*=\s*"(.*)"/m)?.[1];
if (!projectId) fail("No project_id in supabase/config.toml.");

const docker = existsSync("/Applications/Docker.app/Contents/Resources/bin/docker")
  ? "/Applications/Docker.app/Contents/Resources/bin/docker"
  : "docker";

// An invite code in the shape generate_invite_code() makes: OHUN-XXXX-XXXX-XXXX.
const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const block = () =>
  Array.from({ length: 4 }, () => alphabet[Math.floor(Math.random() * alphabet.length)]).join("");
const code = `OHUN-${block()}-${block()}-${block()}`;

try {
  execFileSync(
    docker,
    [
      "exec", "-i", `supabase_db_${projectId}`,
      "psql", "-X", "-q", "-U", "postgres", "-d", "postgres",
      "-c", `insert into public.invites (code, is_bootstrap) values ('${code}', true);`,
    ],
    { stdio: ["ignore", "ignore", "pipe"] },
  );
} catch (error) {
  fail(`Could not put an invite into the local database: ${error.stderr?.toString() ?? error.message}`);
}

// The same call src/app/signup/actions.ts makes for "join", minus the Turnstile token.
const supabase = createClient(api, anonKey);
const { error } = await supabase.auth.signInWithOtp({
  email,
  options: {
    shouldCreateUser: true,
    emailRedirectTo: `${site}/auth/confirm`,
    data: { invite_code: code },
  },
});
if (error) fail(`signInWithOtp failed: ${error.message}`);

// Newest message to that address, once it has arrived.
let text = "";
for (let attempt = 0; attempt < 10 && !text; attempt++) {
  await new Promise((resolve) => setTimeout(resolve, 500));
  const list = await (await fetch(`${mailpit}/api/v1/messages`)).json();
  const mine = list.messages.find((m) => m.To.some((t) => t.Address === email));
  if (mine) text = (await (await fetch(`${mailpit}/api/v1/message/${mine.ID}`)).json()).Text;
}

const link = text.match(/https?:\/\/\S+token_hash=[^\s)]+/)?.[0];
if (!link) {
  fail(
    "No token-hash link in the email. If it is the stock \"Magic Link\" email, the local Auth " +
      "service started before it could fetch the templates: run `docker restart supabase_auth_" +
      `${projectId}\` and try again.\n\n${text}`,
  );
}

console.log(link);
