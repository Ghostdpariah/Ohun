"use client";

import { Moon, Smartphone, Sun, type LucideIcon } from "lucide-react";
import { useTheme } from "@/components/theme-provider";
import type { ThemeChoice } from "@/lib/theme";

const OPTIONS: {
  value: ThemeChoice;
  label: string;
  Icon: LucideIcon;
}[] = [
  { value: "light", label: "Light", Icon: Sun },
  { value: "dark", label: "Dark", Icon: Moon },
  { value: "system", label: "System", Icon: Smartphone },
];

/**
 * Light / Dark / System segmented control from the Settings design.
 * The selected segment is an accent fill with on-accent text.
 */
export function ThemeToggle() {
  const { theme, setTheme } = useTheme();

  return (
    <div
      role="radiogroup"
      aria-label="Appearance"
      className="flex gap-1 rounded-[26px] bg-surface-2 p-1"
    >
      {OPTIONS.map(({ value, label, Icon }) => {
        const selected = theme === value;
        return (
          <button
            key={value}
            type="button"
            role="radio"
            aria-checked={selected}
            onClick={() => setTheme(value)}
            className={[
              "flex h-[var(--h-button)] flex-1 items-center justify-center gap-1.5",
              "rounded-[22px] text-sm transition-colors",
              selected
                ? "bg-accent-fill font-extrabold text-on-accent"
                : "bg-transparent font-bold text-text hover:bg-surface-3",
            ].join(" ")}
          >
            <Icon aria-hidden="true" size={22} strokeWidth={2} />
            {label}
          </button>
        );
      })}
    </div>
  );
}
