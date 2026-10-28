import { Play } from "lucide-react";
import { NEW_DROP } from "@/lib/mock-data";

/** The gold hero card at the top of the feed. */
export function NewDropCard() {
  return (
    <section
      aria-labelledby="new-drop-title"
      className="relative mx-5 mt-3 h-[188px] overflow-hidden rounded-[24px] bg-accent-fill p-5 text-on-accent"
    >
      <svg
        width="190"
        height="190"
        viewBox="0 0 190 190"
        aria-hidden="true"
        className="pointer-events-none absolute -right-[30px] -top-[10px]"
      >
        <circle cx="110" cy="80" r="70" fill="var(--on-accent)" opacity="0.12" />
        <circle cx="130" cy="110" r="38" fill="var(--accent-soft)" />
        <rect
          x="40"
          y="120"
          width="60"
          height="60"
          rx="12"
          fill="var(--on-accent)"
          opacity="0.85"
        />
      </svg>

      <span className="relative inline-block rounded-full bg-on-accent px-2.5 py-1 text-xs font-extrabold text-white">
        {NEW_DROP.badge}
      </span>

      <div className="absolute bottom-5 left-5 right-[90px]">
        <h2
          id="new-drop-title"
          className="text-[26px] font-extrabold leading-[1.1] tracking-[-0.5px]"
        >
          {NEW_DROP.title}
        </h2>
        <p className="mt-1.5 text-sm font-bold">
          {NEW_DROP.artist} · {NEW_DROP.genre}
        </p>
      </div>

      <button
        type="button"
        aria-label={`Play ${NEW_DROP.title}`}
        className="absolute bottom-5 right-5 flex size-14 items-center justify-center rounded-full bg-on-accent text-white"
      >
        <Play aria-hidden="true" size={24} fill="currentColor" strokeWidth={0} />
      </button>
    </section>
  );
}
