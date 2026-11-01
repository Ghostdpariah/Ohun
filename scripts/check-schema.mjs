#!/usr/bin/env node
/**
 * Verifies src/lib/schema-contract.ts against the live database.
 *
 * Uses only the anon key — the same credential the browser gets — so it can
 * never do more than the app itself. For each table it asks PostgREST for every
 * listed column with `limit 0`:
 *
 *   200        the columns exist (rows are irrelevant, RLS may return none)
 *   400/42703  a listed column does not exist -> failure, printed by name
 *   401/403    the table is protected from anon -> acceptable, not verified
 *
 * Exits non-zero if anything is missing or unreachable.
 *
 * Run: npm run check:schema
 */

import { SCHEMA_CONTRACT } from "../src/lib/schema-contract.ts";

const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

if (!url || !anonKey) {
  console.error(
    "check:schema needs NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_ANON_KEY.\n" +
      "Copy .env.example to .env.local and fill them in.",
  );
  process.exit(2);
}

const base = url.replace(/\/$/, "");

let missing = 0;
let unreachable = 0;
let unverified = 0;

for (const [table, spec] of Object.entries(SCHEMA_CONTRACT)) {
  const columns = [...new Set([...spec.read, ...spec.write])];
  const query = `select=${encodeURIComponent(columns.join(","))}&limit=0`;

  let response;
  try {
    response = await fetch(`${base}/rest/v1/${table}?${query}`, {
      headers: {
        apikey: anonKey,
        Authorization: `Bearer ${anonKey}`,
      },
    });
  } catch (cause) {
    console.error(`✗ ${table}: could not reach ${base} — ${cause.message}`);
    unreachable += 1;
    continue;
  }

  if (response.ok) {
    console.log(`✓ ${table} — ${columns.length} columns present`);
    continue;
  }

  // The role may not read the table at all; the columns still exist as far as
  // this check can tell.
  if (response.status === 401 || response.status === 403) {
    console.log(`~ ${table} — protected from the anon key, columns not verified`);
    unverified += 1;
    continue;
  }

  const body = await response.json().catch(() => null);

  if (response.status === 400 && body?.code === "42703") {
    // PostgREST's message names the column, e.g.
    // "column profiles.display_name_set does not exist".
    console.error(`✗ ${table}: ${body.message ?? "a listed column does not exist"}`);
    missing += 1;
    continue;
  }

  console.error(
    `✗ ${table}: HTTP ${response.status} ${body?.message ?? response.statusText}`,
  );
  missing += 1;
}

console.log("");

if (missing > 0) {
  console.error(
    `${missing} table(s) reference columns that do not exist. Add the migration, or fix src/lib/schema-contract.ts.`,
  );
}
if (unreachable > 0) {
  console.error(`${unreachable} table(s) could not be reached.`);
}
if (unverified > 0) {
  console.log(
    `${unverified} table(s) were not verified because anon cannot read them.`,
  );
}

process.exit(missing > 0 || unreachable > 0 ? 1 : 0);
