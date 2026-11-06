"use client";

import { useEffect, useState } from "react";
import { formatTime } from "@/components/player/queue";

type SeekBarProps = {
  position: number;
  duration: number;
  onSeek: (seconds: number) => void;
  /** True until the element has reported a duration. */
  disabled?: boolean;
};

/**
 * The Now Playing seek bar.
 *
 * A range input sits invisibly on top of a drawn track: that gives keyboard
 * support, a screen-reader value and a 44 px touch target for free, while the
 * track, fill and thumb are ours to style with tokens.
 *
 * Dragging moves a local value and only commits on release. Seeking a remote
 * stream on every pixel of a drag would fire dozens of range requests for one
 * gesture.
 */
export function SeekBar({
  position,
  duration,
  onSeek,
  disabled = false,
}: SeekBarProps) {
  const [dragging, setDragging] = useState(false);
  const [draft, setDraft] = useState(position);

  // Follow the element unless the person is currently dragging.
  useEffect(() => {
    if (!dragging) setDraft(position);
  }, [position, dragging]);

  const total = Number.isFinite(duration) && duration > 0 ? duration : 0;
  const value = Math.min(Math.max(draft, 0), total || 0);
  const percent = total > 0 ? (value / total) * 100 : 0;

  function commit() {
    if (!dragging) return;
    setDragging(false);
    if (total > 0) onSeek(value);
  }

  return (
    <div>
      <div className="relative flex h-11 items-center">
        {/* Drawn track */}
        <div
          aria-hidden="true"
          className="relative h-1.5 w-full rounded-full bg-track"
        >
          <div
            className="absolute left-0 top-0 h-1.5 rounded-full bg-accent-fill"
            style={{ width: `${percent}%` }}
          />
          <div
            className="absolute top-1/2 size-4 -translate-x-1/2 -translate-y-1/2 rounded-full bg-text"
            style={{ left: `${percent}%` }}
          />
        </div>

        {/* The real control, invisible but focusable */}
        <input
          type="range"
          min={0}
          max={total || 1}
          step={1}
          value={value}
          disabled={disabled || total === 0}
          aria-label="Seek"
          aria-valuetext={`${formatTime(value)} of ${formatTime(total)}`}
          onChange={(event) => {
            setDragging(true);
            setDraft(Number(event.target.value));
          }}
          onPointerUp={commit}
          onTouchEnd={commit}
          onKeyUp={commit}
          onBlur={commit}
          className="absolute inset-0 h-full w-full cursor-pointer opacity-0 disabled:cursor-default"
        />
      </div>

      <div className="flex justify-between text-xs text-muted">
        <span>{formatTime(value)}</span>
        <span>{total > 0 ? formatTime(total) : "--:--"}</span>
      </div>
    </div>
  );
}
