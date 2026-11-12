/**
 * The banner above both legal documents.
 *
 * It names no version. The version string is a database value — app_settings
 * .terms_version, which consent is recorded against — and reading it here
 * would mean an RPC on a page anybody can open signed out. current_terms_
 * version() is revoked from anon (0019), so the call would fail for exactly
 * the people most likely to be reading: somebody deciding whether to join,
 * sent here from a /join link before they have an account.
 *
 * Nothing is lost by leaving it out. A reader needs to know the wording is not
 * final, which is what this says. Which version their consent was filed under
 * is a record-keeping question, not something the document has to answer.
 */
export function DraftBanner() {
  return (
    <div
      role="note"
      aria-label="Draft notice"
      className="mt-2 rounded-[20px] border-2 border-accent-fill bg-surface-1 px-4 py-3.5"
    >
      <p className="text-sm font-extrabold">Draft</p>
      <p className="mt-1 text-[13px] leading-[1.5] text-muted">
        This wording is not final and has not been checked by a lawyer. It will
        be replaced before Ohun opens beyond the closed beta.
      </p>
    </div>
  );
}
