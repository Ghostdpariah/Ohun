/** Decorative artwork from the signup reference. Purely ornamental. */
export function SignupArt() {
  return (
    <svg
      width="342"
      height="130"
      viewBox="0 0 342 130"
      aria-hidden="true"
      className="mt-2 h-auto w-full"
    >
      <circle cx="64" cy="66" r="48" fill="var(--accent-fill)" />
      <rect
        x="120"
        y="22"
        width="86"
        height="86"
        rx="18"
        fill="var(--cover-blue)"
        transform="rotate(12 163 65)"
      />
      <circle cx="262" cy="52" r="34" fill="var(--cover-teal)" />
      <circle
        cx="296"
        cy="100"
        r="18"
        fill="none"
        stroke="var(--text)"
        strokeWidth="5"
      />
      <path d="M214 118l24-40 24 40z" fill="var(--text)" />
    </svg>
  );
}
