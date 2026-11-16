import type { DbError } from "@/lib/profile/queries";

/**
 * Plain failure page for a database error.
 *
 * Development shows the table, SQLSTATE and message so a broken migration is
 * obvious. Production shows nothing about the schema — the details are already
 * in the server log.
 */
export function DatabaseError({
  table,
  error,
}: {
  table: string;
  error: DbError;
}) {
  const showDetails = process.env.NODE_ENV !== "production";

  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col justify-center px-5 pb-[env(safe-area-inset-bottom)] pt-[env(safe-area-inset-top)]">
      <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">
        Something went wrong
      </h1>
      <p className="mt-2 text-sm leading-[1.45] text-muted">
        We could not load your data just now. This is a fault on our side, not
        yours.
      </p>

      {showDetails ? (
        <pre className="mt-4 overflow-x-auto rounded-input border border-danger px-4 py-3 text-[12px] leading-[1.5] whitespace-pre-wrap text-danger">
          {`table: ${table}\ncode: ${error.code}\nmessage: ${error.message}`}
        </pre>
      ) : null}
    </div>
  );
}
