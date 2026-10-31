import "server-only";

type LoggableError = {
  code?: string | null;
  status?: number;
  message?: string;
};

/**
 * Development-only error logging for auth and RPC failures.
 *
 * Logs code, status and message and nothing else. The email address and the
 * invite code are deliberately absent: a terminal scrollback, a pasted log or
 * a bug report would otherwise carry both.
 */
export function logDevError(scope: string, error: LoggableError): void {
  if (process.env.NODE_ENV === "production") return;

  console.error(`[${scope}]`, {
    code: error.code ?? null,
    status: error.status ?? null,
    message: error.message ?? null,
  });
}
