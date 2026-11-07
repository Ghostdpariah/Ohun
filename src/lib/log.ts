import "server-only";

type LoggableError = {
  code?: string | null;
  status?: number;
  message?: string | null;
  details?: string | null;
  hint?: string | null;
};

const UUID = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi;

/**
 * Postgres puts row ids in its error text — 'Key (id)=(7a7a1111-…) already
 * exists', 'insert or update on table "tracks" violates foreign key constraint
 * … (artist_id)=(…)'. Eight characters is enough to recognise which row a log
 * is about, and short enough that a pasted log is not a row payload.
 */
function shortenIds(text: string | null | undefined): string | null {
  if (!text) return null;
  return text.replace(UUID, (id) => `${id.slice(0, 8)}…`);
}

/**
 * One shape for both loggers.
 *
 * `details` and `hint` are not decoration: a PostgREST failure such as
 * "Could not find the function public.artist_photo_path(p_artist_id) in the
 * schema cache" carries its whole explanation in `details`/`hint`, and logging
 * only code and message prints an empty object that says nothing.
 */
function fields(error: LoggableError) {
  return {
    code: error.code ?? null,
    status: error.status ?? null,
    message: shortenIds(error.message),
    details: shortenIds(error.details),
    hint: shortenIds(error.hint),
  };
}

/**
 * Development-only error logging for auth and RPC failures.
 *
 * Never a row payload: no email address, no invite code. A terminal scrollback,
 * a pasted log or a bug report would otherwise carry both.
 */
export function logDevError(scope: string, error: LoggableError): void {
  if (process.env.NODE_ENV === "production") return;

  console.error(`[${scope}]`, fields(error));
}

/**
 * Always logs, in every environment.
 *
 * Used where a failure must not disappear: a lookup that errored is not the
 * same as a lookup that found nothing, and treating them alike is how a broken
 * schema turns into "you are not a member".
 */
export function logServerError(scope: string, error: LoggableError): void {
  console.error(`[${scope}]`, fields(error));
}
