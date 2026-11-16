import { AdminFrame } from "@/components/admin/admin-frame";
import { HubCard } from "@/components/admin/hub-card";
import type { HubCounts } from "@/lib/admin/hub";
import { sectionsFor, type AdminSection } from "@/lib/admin/sections";

/**
 * What the hub draws for a role and a set of counts: pure presentation, no data
 * fetching, so every combination (manager, admin, counts missing) can be looked
 * at without a database. The page (src/app/admin/(hub)/page.tsx) decides who may
 * see it and fetches the counts.
 */
/** The badge for a card, from what could be read. Undefined means no badge. */
function badgeFor(
  id: AdminSection["id"],
  counts: HubCounts,
): { badge: number | string; label: string; attention?: boolean } | undefined {
  switch (id) {
    case "reports":
      return counts.reports === null
        ? undefined
        : { badge: counts.reports, label: `${counts.reports} open`, attention: true };
    case "artist-requests":
      return counts.applications === null
        ? undefined
        : {
            badge: counts.applications,
            label: `${counts.applications} pending`,
            attention: true,
          };
    case "team":
      return counts.team === null
        ? undefined
        : { badge: counts.team, label: `${counts.team} with a role` };
    case "limits":
      return counts.signupsOpen === null
        ? undefined
        : {
            badge: counts.signupsOpen ? "Open" : "Paused",
            label: counts.signupsOpen ? "Sign-ups are open" : "Sign-ups are paused",
          };
    case "reversals": {
      // Takedowns in force plus members suspended. If either could not be read the
      // sum would be wrong, so there is no number.
      if (counts.takedowns === null || counts.suspended === null) return undefined;
      const active = counts.takedowns + counts.suspended;
      return { badge: active, label: `${active} in force` };
    }
    default:
      return undefined;
  }
}

export function HubView({
  roles,
  counts,
}: {
  roles: { isManager: boolean; isAdmin: boolean };
  counts: HubCounts;
}) {
  const sections = sectionsFor(roles);

  const shared = sections.filter((section) => section.requires === "manager");
  const adminOnly = sections.filter((section) => section.requires === "admin");

  const card = (section: AdminSection) => {
    const badge = badgeFor(section.id, counts);

    return (
      <HubCard
        key={section.id}
        href={section.href}
        title={section.title}
        description={section.description}
        badge={badge?.badge}
        badgeLabel={badge?.label}
        attention={badge?.attention}
      />
    );
  };

  return (
    <AdminFrame title="Admin" backHref="/settings">
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        {roles.isAdmin ? "You are an admin." : "You are a manager."}
      </p>

      <div className="mt-4 flex flex-col gap-3">{shared.map(card)}</div>

      {adminOnly.length > 0 ? (
        <>
          <h2 className="mb-3 mt-7 text-lg font-extrabold">Admin only</h2>
          <div className="flex flex-col gap-3">{adminOnly.map(card)}</div>
        </>
      ) : null}
    </AdminFrame>
  );
}
