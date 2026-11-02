import { Shield } from "lucide-react";

export function PrivacyNote() {
  return (
    <div className="mt-5 flex items-center gap-3 rounded-input bg-surface-1 px-4 py-3.5">
      <Shield
        aria-hidden="true"
        size={24}
        strokeWidth={2}
        className="shrink-0 text-accent-text"
      />
      <div className="text-[13px] leading-[1.4] text-muted">
        <p>
          Your WhatsApp or Instagram handle stays private until you and the
          other person both agree.
        </p>
        <p className="mt-1">
          What you type in song search is sent to Apple’s search service.
        </p>
      </div>
    </div>
  );
}
