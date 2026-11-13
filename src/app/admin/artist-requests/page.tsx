import type { Metadata } from "next";
import { AdminFrame, AdminRefusal } from "@/components/admin/admin-frame";
import { ApplicationRow } from "@/components/admin/application-row";
import { DatabaseError } from "@/components/database-error";
import { isDecisionOutcome } from "@/app/admin/artist-requests/actions";
import { listPendingApplications } from "@/lib/artists/admin";
import { cachedIsManager } from "@/lib/referrals/queries";
import { timeAgo } from "@/lib/time";

export const metadata: Metadata = {
  title: "Artist requests — Ohun",
};

/**
 * /admin/artist-requests — the manager queue.
 *
 * Oldest first, because it is a queue and the person who has waited longest
 * should be the one at the top.
 *
 * Like /admin/links, this screen is not the boundary: decide_application()
 * raises manager_only in Postgres, and this gate decides what to render.
 *
 * What the QUEUE cannot tell a manager, deliberately: who the applicant is
 * beyond their display name. list_pending_applications() returns no user id
 * and no email (0024). Browsing applications you have not decided teaches you
 * nothing about the people behind them.
 *
 * Deciding one is different. decide_application() hands the applicant's
 * address back (0025) so the server action can email them, and that address
 * never reaches this page — it is read inside the action and passed to the
 * mail API. The manager sees only whether the message went. docs/SECURITY.md
 * records what that means for a manager who calls the RPC directly.
 */
export default async function ArtistRequestsPage({
  searchParams,
}: {
  searchParams: Promise<{ done?: string; mail?: string }>;
}) {
  const params = await searchParams;

  // Closed sets, and nothing from the URL is echoed: the values only choose
  // which fixed sentences to show.
  const done = isDecisionOutcome(params.done) ? params.done : null;
  const unsent = done !== null && params.mail === "0";

  // Awaited alone, before anything else: nothing here should be fetched for
  // somebody who may not be allowed to see any of it.
  const manager = await cachedIsManager();

  if (manager.status === "error") {
    return (
      <AdminFrame title="Artist requests">
        <DatabaseError table="is_manager" error={manager.error} />
      </AdminFrame>
    );
  }

  if (!manager.data) {
    return (
      <AdminFrame title="Artist requests">
        <AdminRefusal reason="manager_only" />
      </AdminFrame>
    );
  }

  const applications = await listPendingApplications();

  // The queue IS the screen. A failure takes the page down with its code
  // rather than rendering an empty list that reads as "nobody has applied".
  if (applications.status === "error") {
    return (
      <AdminFrame title="Artist requests">
        <DatabaseError
          table="list_pending_applications"
          error={applications.error}
        />
      </AdminFrame>
    );
  }

  const queue = applications.data;

  return (
    <AdminFrame title="Artist requests">
      {done ? (
        <div
          role="status"
          className="mt-2 rounded-[20px] bg-surface-1 p-4 text-[13px] leading-[1.45]"
        >
          {done === "approved" ? (
            <p>
              <span className="font-bold">Done — they are an artist now.</span>{" "}
              They can upload tracks, and they have a page and a referral link
              of their own.
            </p>
          ) : (
            <p>
              <span className="font-bold">Declined.</span> They can apply again
              with a different name, and they are not told who decided.
            </p>
          )}

          {/*
            The decision stands either way — it is already written. This is
            only about whether the applicant heard about it, and the manager
            is the one person who can do anything about that.
          */}
          {unsent ? (
            <p className="mt-2 text-danger">
              We could not email them, so they do not know yet. Tell them
              yourself if you can.
            </p>
          ) : null}
        </div>
      ) : null}

      {queue.length === 0 ? (
        <div className="mt-2 rounded-[20px] bg-surface-1 p-6">
          <h2 className="text-lg font-extrabold">Nothing waiting</h2>
          <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">
            Applications land here as members send them. There is nothing to do
            until one does.
          </p>
        </div>
      ) : (
        queue.map((application) => (
          <ApplicationRow
            key={application.id}
            application={application}
            appliedAgo={timeAgo(application.created_at)}
          />
        ))
      )}

      {queue.length > 0 ? (
        <p className="mt-3 text-xs leading-[1.5] text-muted">
          Oldest first, up to 200. Approving cannot be undone from here — an
          artist is removed in the SQL editor. You cannot decide your own
          application unless you are an admin.
        </p>
      ) : null}
    </AdminFrame>
  );
}
