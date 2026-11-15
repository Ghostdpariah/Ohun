/**
 * The word the block copy uses for a person.
 *
 * A member's display name is "Tolu A." and the design writes "Block Tolu" and
 * "Tolu won't know", so the verb takes the first word. A name with no space (an
 * artist's stage name, or the placeholder "A member") is used whole: cutting
 * "A member" down to "A" would read as a typo.
 */
export function firstName(displayName: string): string {
  const trimmed = displayName.trim();
  if (trimmed === "" || trimmed === "A member") return trimmed || "this person";

  const [first] = trimmed.split(/\s+/);

  return first;
}

/** The single letter an initials avatar shows. */
export function initialOf(displayName: string): string {
  return displayName.trim().slice(0, 1).toUpperCase() || "?";
}
