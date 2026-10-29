import * as React from "react";
import { cn } from "@/lib/utils";

/**
 * shadcn/ui Input, sized to the signup design: 56 px tall, 16 px radius,
 * 2 px border, filled with surface-1.
 */
function Input({ className, type, ...props }: React.ComponentProps<"input">) {
  return (
    <input
      type={type}
      data-slot="input"
      className={cn(
        "h-[var(--h-input)] w-full min-w-0 rounded-input border-2 border-border",
        "bg-surface-1 px-4 text-base text-text",
        "placeholder:text-muted",
        "outline-none transition-colors focus-visible:border-accent-text",
        "disabled:cursor-not-allowed disabled:opacity-50",
        "aria-invalid:border-danger",
        className,
      )}
      {...props}
    />
  );
}

export { Input };
