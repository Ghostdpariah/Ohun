"use client";

import { useState } from "react";
import { User } from "lucide-react";
import { cn } from "@/lib/utils";

type AvatarProps = {
  name?: string | null;
  /** A signed URL, or null when there is no photo to show. Never a path. */
  src?: string | null;
  size?: number;
  className?: string;
  /**
   * What to draw when there is no picture, or when the URL fails. The profile
   * screen shows the person's initial; the artist page shows a silhouette.
   */
  fallback?: "initial" | "silhouette";
};

/**
 * Circular avatar.
 *
 * A client component for one reason: `onError`. A signed URL expires after five
 * minutes, and a page held open longer than that can still try to load a stale
 * one — the image is the only place that failure is visible, so the fallback is
 * driven from here rather than from the server, which cannot know.
 *
 * The failed URL is remembered by value, not by a boolean: when a new photo is
 * uploaded the parent passes a new URL, the comparison stops matching, and the
 * image is tried again without an effect and without a stale frame.
 *
 * The image is a plain <img> with width, height and loading="lazy" — no
 * next/image, because a signed expiring URL cannot be cached by the optimizer
 * and proxying it would put every thumbnail through the app server.
 *
 * The fallback is decorative — callers render the name beside it — so it is
 * hidden from assistive technology unless `label` is passed.
 */
export function Avatar({
  name,
  src,
  size = 44,
  className,
  fallback = "initial",
  label,
}: AvatarProps & { label?: string }) {
  const [failedSrc, setFailedSrc] = useState<string | null>(null);

  const initial = (name ?? "").trim().charAt(0).toUpperCase() || "?";
  const box = { width: size, height: size };

  const hasImage =
    typeof src === "string" && src.length > 0 && failedSrc !== src;

  if (hasImage) {
    return (
      // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
      <img
        src={src}
        alt={label ?? (name ? `Profile photo of ${name}` : "Profile photo")}
        width={size}
        height={size}
        loading="lazy"
        decoding="async"
        style={box}
        onError={() => setFailedSrc(src)}
        className={cn("shrink-0 rounded-full object-cover", className)}
      />
    );
  }

  return (
    <span
      aria-hidden={label ? undefined : true}
      aria-label={label}
      role={label ? "img" : undefined}
      style={
        fallback === "initial"
          ? { ...box, fontSize: Math.round(size * 0.42) }
          : box
      }
      className={cn(
        "flex shrink-0 select-none items-center justify-center rounded-full",
        "bg-surface-2 font-extrabold leading-none text-text",
        className,
      )}
    >
      {fallback === "silhouette" ? (
        <User
          aria-hidden="true"
          size={Math.round(size * 0.58)}
          strokeWidth={2.4}
        />
      ) : (
        initial
      )}
    </span>
  );
}
