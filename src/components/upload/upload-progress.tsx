type UploadProgressProps = {
  fraction: number;
  label: string;
};

/**
 * A simple progress bar with a phase label, shown during the upload sequence.
 *
 * The fraction is approximate: the supabase-js v2 client does not expose
 * byte-level upload progress, so the upload-client divides the sequence into
 * phases and reports each phase as complete. The bar still moves, which is
 * what matters for the person waiting.
 */
export function UploadProgress({ fraction, label }: UploadProgressProps) {
  const pct = Math.round(fraction * 100);

  return (
    <div className="mt-4" role="status" aria-live="polite">
      <div className="flex items-center justify-between text-[13px] text-muted">
        <span className="font-bold">{label}</span>
        <span>{pct}%</span>
      </div>
      <div className="mt-2 h-2 overflow-hidden rounded-full bg-surface-2">
        <div
          className="h-full bg-accent-fill transition-[width] duration-200"
          style={{ width: `${pct}%` }}
        />
      </div>
    </div>
  );
}
