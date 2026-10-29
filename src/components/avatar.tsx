import { cn } from "@/lib/utils";

type AvatarProps = {
  name?: string | null;
  /** Null until the person uploads a photo (M2). */
  src?: string | null;
  size?: number;
  className?: string;
};

/**
 * Circular avatar with an initial fallback, per the design notes: show the
 * person's initial when there is no photo.
 *
 * Decorative by default — callers render the name next to it. Pass
 * `label` when the avatar stands alone and needs its own accessible name.
 */
export function Avatar({
  name,
  src,
  size = 44,
  className,
  label,
}: AvatarProps & { label?: string }) {
  const initial = (name ?? "").trim().charAt(0).toUpperCase() || "?";
  const box = { width: size, height: size };

  if (src) {
    return (
      // eslint-disable-next-line @next/next/no-img-element -- remote cover art
      <img
        src={src}
        alt={label ?? name ?? "Profile photo"}
        width={size}
        height={size}
        loading="lazy"
        decoding="async"
        style={box}
        className={cn("shrink-0 rounded-full object-cover", className)}
      />
    );
  }

  return (
    <span
      aria-hidden={label ? undefined : true}
      aria-label={label}
      role={label ? "img" : undefined}
      style={{ ...box, fontSize: Math.round(size * 0.42) }}
      className={cn(
        "flex shrink-0 select-none items-center justify-center rounded-full",
        "bg-surface-2 font-extrabold leading-none text-text",
        className,
      )}
    >
      {initial}
    </span>
  );
}
