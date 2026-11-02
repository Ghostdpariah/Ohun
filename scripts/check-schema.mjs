#!/usr/bin/env node
/**
 * Prints a single SQL statement that checks src/lib/schema-contract.ts against
 * the live database.
 *
 * This script does not talk to Supabase. It reads the contract, renders a
 * `with expected(tbl, col) as (values ...)` list, and prints it — you paste the
 * result into the Supabase SQL Editor yourself. That way the check needs no
 * credential at all: not the anon key, and certainly not service_role.
 *
 * The query left-joins the expected pairs to information_schema.columns for the
 * public schema. Any column the code expects but the database lacks comes back
 * as a row. No rows returned = the code and the database agree.
 *
 * Run: npm run check:schema
 */

import { SCHEMA_CONTRACT } from "../src/lib/schema-contract.ts";

const TABLE = "public";

/** Every (table, column) pair the app depends on, de-duplicated and ordered. */
const pairs = [];

for (const table of Object.keys(SCHEMA_CONTRACT).sort()) {
  const spec = SCHEMA_CONTRACT[table];
  const columns = [...new Set([...spec.read, ...spec.write])].sort();

  for (const column of columns) {
    pairs.push([table, column]);
  }
}

if (pairs.length === 0) {
  console.error("src/lib/schema-contract.ts is empty — nothing to check.");
  process.exit(1);
}

/**
 * Single-quoted SQL literals. Contract names are our own identifiers, but they
 * still go through this: a typo containing an apostrophe would otherwise end
 * the literal and produce a confusing syntax error instead of a clear one.
 */
function sqlLiteral(value) {
  return `'${value.replace(/'/g, "''")}'`;
}

const values = pairs
  .map(([table, column]) => `    (${sqlLiteral(table)}, ${sqlLiteral(column)})`)
  .join(",\n");

const sql = `with expected(tbl, col) as (
  values
${values}
)
select
  e.tbl  as missing_table_or_column,
  e.col  as column_name
from expected e
left join information_schema.columns c
  on c.table_schema = '${TABLE}'
 and c.table_name   = e.tbl
 and c.column_name  = e.col
where c.column_name is null
order by e.tbl, e.col;`;

console.log(
  "Paste this into the Supabase SQL Editor. No rows returned means the code and database agree.",
);
console.log("");
console.log(sql);
