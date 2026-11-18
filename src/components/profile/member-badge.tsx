/**
 * "Invited member". The label under a display name.
 *
 * Replaced the first VerifiedBadge and its "OAU verified" copy, which claimed
 * something no part of this app did. Since migration 0037 there IS a check, a
 * code sent to an @student.oauife.edu.ng address, and the tappable OauBadge
 * (src/components/verify/oau-badge.tsx) shows it beside this one with the exact
 * words CLAUDE.md rule 6 allows. This label stays what it was: how somebody got in. Nothing checks that a member studies at OAU and
 * nothing checks their age — they tick two boxes and we record that they
 * ticked them. Rule 6 in CLAUDE.md: do not claim verification anywhere.
 *
 * NO GLYPH, deliberately. The old mark was a tick in a rosette, which is the
 * shape every platform uses for a verified account: keeping the rosette and
 * dropping only the tick would still read as a verification mark to anybody
 * who glanced at it, and the copy change would be undone by the picture.
 *
 * Not accent-coloured either. Gold or blue reads as an endorsement, and this
 * is a statement of fact — you got in through somebody's invite — so it is a
 * neutral pill in the same style as the kind pills on /admin/links.
 */
export function MemberBadge() {
  return (
    <span className="inline-flex items-center rounded-full bg-surface-2 px-2.5 py-[3px] text-xs font-bold text-muted">
      Invited member
    </span>
  );
}
