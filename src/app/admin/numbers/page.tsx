import type { Metadata } from "next";
import { AdminFrame, AdminRefusal } from "@/components/admin/admin-frame";
import { DatabaseError } from "@/components/database-error";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { getBetaNumbers } from "@/lib/admin/numbers";
import {
  NUMBERS_PATH,
  RANGE_PROBLEMS,
  numbersRows,
  resolveRange,
} from "@/lib/admin/numbers-constants";
import { cachedMyRoles } from "@/lib/artists/applications";

export const metadata: Metadata = {
  title: "Beta numbers",
};

/**
 * /admin/numbers: totals for a range of days, for managers and admins.
 *
 * Not the boundary. beta_numbers() raises manager_only in Postgres, and the anon key
 * is public, so this decides only what to render (see /admin/links).
 *
 * ---- what it shows, and what it cannot ------------------------------------------
 *
 * One table: the metric, its value and a plain definition. No charts. The function
 * returns ONE row of counts, rates and a median: no ids, no names, no per-person
 * rows, and admins and managers are left out of every count (0038). The note at the
 * top says the one thing the function cannot prevent: with a handful of members a
 * total of 1 is a person.
 *
 * The range is in the URL (a plain GET form), so a view can be bookmarked and sent
 * to a teammate, and the back button works. It is Lagos days, both ends included,
 * and the default is today and the six days before it.
 *
 * Until 0038 is applied the function does not exist; the page says so in words
 * instead of failing.
 */
export default async function AdminNumbersPage({
  searchParams,
}: {
  searchParams: Promise<{ from?: string; to?: string }>;
}) {
  const params = await searchParams;

  // Awaited alone, before anything is fetched for somebody who may not see it.
  const roles = await cachedMyRoles();

  if (roles.status === "error") {
    return (
      <AdminFrame title="Beta numbers">
        <DatabaseError table="my_roles" error={roles.error} />
      </AdminFrame>
    );
  }

  if (!roles.data.isManager) {
    return (
      <AdminFrame title="Beta numbers">
        <AdminRefusal reason="manager_only" />
      </AdminFrame>
    );
  }

  const range = resolveRange(params.from, params.to);
  const result = range.ok ? await getBetaNumbers(range.from, range.to) : null;

  if (result?.status === "error") {
    return (
      <AdminFrame title="Beta numbers">
        <DatabaseError table="beta_numbers" error={result.error} />
      </AdminFrame>
    );
  }

  return (
    <AdminFrame title="Beta numbers">
      <p
        role="note"
        className="mt-2 rounded-input bg-surface-2 px-4 py-3 text-[13px] leading-[1.45]"
      >
        Totals only. With few members, small numbers can point to a person: keep
        this page inside the team.
      </p>

      <form action={NUMBERS_PATH} method="get" className="mt-5">
        <div className="grid grid-cols-2 gap-3">
          <div>
            <Label htmlFor="numbers-from">From</Label>
            <Input
              id="numbers-from"
              name="from"
              type="date"
              defaultValue={range.from}
              required
              aria-invalid={range.ok ? undefined : true}
              aria-describedby={range.ok ? undefined : "numbers-problem"}
              className="font-bold"
            />
          </div>
          <div>
            <Label htmlFor="numbers-to">To</Label>
            <Input
              id="numbers-to"
              name="to"
              type="date"
              defaultValue={range.to}
              required
              aria-invalid={range.ok ? undefined : true}
              aria-describedby={range.ok ? undefined : "numbers-problem"}
              className="font-bold"
            />
          </div>
        </div>

        <p className="mt-2 text-xs leading-[1.45] text-muted">
          Lagos days, both ends included. Today counts so far.
        </p>

        {range.ok ? null : (
          <p id="numbers-problem" role="alert" className="mt-2 text-[13px] text-danger">
            {RANGE_PROBLEMS[range.reason]}
          </p>
        )}

        <Button type="submit" size="lg" className="mt-4 w-full">
          Show numbers
        </Button>
      </form>

      {result?.status === "not_applied" ? (
        <div role="status" className="mt-6 rounded-[20px] bg-surface-1 p-6">
          <h2 className="text-lg font-extrabold">Not set up in the database yet</h2>
          <p className="mt-2 text-[15px] leading-[1.5] text-muted">
            These numbers come from a database function that has not been applied
            here (migration 0038). Apply it in the SQL editor, then reload.
          </p>
        </div>
      ) : null}

      {result?.status === "ok" ? (
        <table className="mt-6 w-full border-collapse text-left">
          <caption className="sr-only">
            Beta numbers from {range.ok ? range.from : ""} to {range.ok ? range.to : ""}
          </caption>
          <thead>
            <tr className="border-b border-border text-xs font-bold uppercase tracking-[0.04em] text-muted">
              <th scope="col" className="py-2 pr-3 font-bold">
                Metric
              </th>
              <th scope="col" className="py-2 text-right font-bold">
                Value
              </th>
            </tr>
          </thead>
          <tbody>
            {numbersRows(result.data).map((row) => (
              <tr key={row.key} className="border-b border-border align-top">
                <th scope="row" className="py-3 pr-3 text-left font-normal">
                  <span className="block text-[15px] font-bold">{row.metric}</span>
                  <span className="mt-0.5 block text-[13px] leading-[1.45] text-muted">
                    {row.definition}
                  </span>
                </th>
                <td className="py-3 text-right text-[15px] font-extrabold tabular-nums whitespace-nowrap">
                  {row.value}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      ) : null}
    </AdminFrame>
  );
}
