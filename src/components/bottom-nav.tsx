"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { ChartColumn, House, User, Users } from "lucide-react";

const TABS = [
  { href: "/feed", label: "Feed", Icon: House },
  { href: "/chart", label: "Chart", Icon: ChartColumn },
  { href: "/matches", label: "Matches", Icon: Users },
  { href: "/profile", label: "Profile", Icon: User },
];

export function BottomNav() {
  const pathname = usePathname();

  return (
    <nav
      aria-label="Main"
      className="flex h-[calc(var(--h-nav)+env(safe-area-inset-bottom))] shrink-0 items-center justify-around border-t border-border bg-bg pb-[max(0.5rem,env(safe-area-inset-bottom))]"
    >
      {TABS.map(({ href, label, Icon }) => {
        const active = pathname === href || pathname.startsWith(`${href}/`);
        return (
          <Link
            key={href}
            href={href}
            aria-current={active ? "page" : undefined}
            className={[
              "flex h-[var(--h-button-lg)] w-20 flex-col items-center justify-center gap-1",
              "text-xs font-bold transition-colors",
              active ? "text-accent-text" : "text-muted hover:text-text",
            ].join(" ")}
          >
            <Icon
              aria-hidden="true"
              size={24}
              strokeWidth={2}
              strokeLinecap="round"
              strokeLinejoin="round"
            />
            {label}
          </Link>
        );
      })}
    </nav>
  );
}
