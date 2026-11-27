/**
 * Every referral failure, in one place.
 *
 * The functions in 0016-0019 and 0024 raise named exceptions, and PostgREST
 * hands the name back as `error.message`. This module is the only place those
 * names become words a person reads. Pages and actions import from here; none of
 * them writes its own copy, so the same refusal cannot read two different ways
 * on two screens.
 *
 * No "server-only": the join form and the admin forms render these, and both
 * are client components.
 *
 * Three rules the copy follows:
 *
 *   * It never reveals which ceiling was hit. 'referral_full', 'campus_full'
 *     and 'daily_join_limit' are three different codes in the database — the
 *     caps are checked separately so the logs can tell them apart — but the
 *     join page says the same thing for all three, because telling a visitor
 *     which one is binding leaks the campus headcount.
 *   * It never reveals whether something exists. 'referral_invalid' reads as a
 *     broken link, not as "no such link".
 *   * It says what to do next, because a message with no action is just an
 *     apology.
 */

export type ReferralMessage = {
  title: string;
  body: string;
};

/**
 * Keyed by the exception name the function raises, not by SQLSTATE. The name is
 * what PostgREST surfaces, and it survives a code being renumbered.
 */
export const REFERRAL_ERRORS = {
  // ---- 0017, the join -----------------------------------------------------
  referral_invalid: {
    title: "That link does not work",
    body: "Check it against the message you were sent — a character may have been dropped. Ask the person who shared it for a fresh one.",
  },
  referral_inactive: {
    title: "That link has been switched off",
    body: "Ask the person who shared it for a new one, or sign in if you are already a member.",
  },
  // The three ceilings deliberately share one message. See the note above.
  referral_full: {
    title: "This link is full",
    body: "Every place on it has been taken. Ask the person who shared it whether they have another, or try again another day.",
  },
  campus_full: {
    title: "This link is full",
    body: "Every place on it has been taken. Ask the person who shared it whether they have another, or try again another day.",
  },
  daily_join_limit: {
    title: "This link is full",
    body: "Every place on it has been taken. Ask the person who shared it whether they have another, or try again another day.",
  },
  signups_closed: {
    title: "Ohun is not taking new members right now",
    body: "Sign-ups are paused. Sign in if you are already a member, and try your link again later.",
  },
  consent_required: {
    title: "Both boxes need ticking",
    body: "We need you to confirm you are 18 or older and that you agree to the Terms and Privacy Policy.",
  },
  already_member: {
    title: "You are already a member",
    body: "There is nothing to join — sign in and carry on.",
  },
  terms_version_mismatch: {
    title: "Our terms changed while you were reading",
    body: "Nothing went wrong. Have another look and tick the boxes again — we only record consent against the text you were actually shown.",
  },
  not_a_member: {
    title: "You need an invite to get in",
    body: "This account has not joined yet. Open a friend's invite link, or enter an invite code.",
  },

  // ---- 0018, the manager surface ------------------------------------------
  manager_only: {
    title: "That is a manager action",
    body: "Your account cannot do this. Ask an admin if you think it should.",
  },
  admin_only: {
    title: "That is an admin action",
    body: "Managers can create and switch links; changing the campus limits or the terms version is admin-only.",
  },
  link_not_found: {
    title: "That link is gone",
    body: "It may have been deleted since the page loaded. Reload and try again.",
  },
  invalid_link: {
    title: "Check the details",
    body: "A slug is 2 to 31 characters, lowercase letters, numbers and hyphens. A label is 1 to 60 characters, and a cap is between 1 and 5000.",
  },
  slug_reserved: {
    title: "That word is reserved",
    body: "Some words are kept for the site itself or would look like an official Ohun link. Pick another.",
  },
  invalid_limit: {
    title: "Check the numbers",
    body: "Members must be 1 to 5000, joins per day 1 to 2000, and each link default 1 to 5000.",
  },
  invalid_terms_version: {
    title: "Check the version",
    body: "A version is 1 to 40 characters and cannot be blank.",
  },

  // ---- 0024, artist applications and the team roster ----------------------
  //
  // consent_required, not_a_member, manager_only, admin_only and
  // not_authenticated are REUSED from the blocks above rather than restated:
  // 0024 raises the same names for the same reasons, and a second copy of
  // "that is an admin action" is how the two drift apart.
  already_artist: {
    title: "You are already an artist",
    body: "Your artist page and upload screen are in Settings under Your music.",
  },
  application_pending: {
    title: "We are still looking at your last one",
    body: "You can only have one application open at a time. We will tell you either way.",
  },
  application_not_open: {
    title: "That one has been decided",
    body: "Somebody may have got to it first. Reload the list to see what is left.",
  },
  artist_name_taken: {
    title: "That name is taken",
    body: "Another artist on campus is already using it. Pick something else — it does not have to be your real name.",
  },
  own_application: {
    title: "You cannot decide your own",
    body: "Ask another manager, or an admin, to look at it.",
  },
  last_admin: {
    title: "Somebody has to be an admin",
    body: "Make somebody else an admin first, then come back and remove this one.",
  },
  no_such_member: {
    title: "No account with that address",
    body: "They need to sign up first, then you can give them a role. Check the spelling, or ask them which address they used.",
  },
  invalid_name: {
    title: "Check the name",
    body: "An artist name is 1 to 40 characters and cannot be blank.",
  },
  invalid_email: {
    title: "Check the address",
    body: "That does not look like an email address.",
  },

  // ---- 0035 and 0036, notification switches and account deletion ----------
  not_on_team: {
    title: "They do not have a role",
    body: "Only managers and admins get these emails. Give them a role first, then come back to this switch.",
  },
  // Never shown to a member: the arrival emails fall back to the single address.
  // It is here so the Team page's switch has words if the key is ever the problem.
  notify_key_invalid: {
    title: "Notification emails are not set up",
    body: "The key the app uses to find the recipients is missing or does not match. Until it is fixed, those emails go to the fallback address.",
  },
  confirmation_required: {
    title: "Type DELETE to confirm",
    body: "Type the word DELETE in capitals, exactly, then try again.",
  },
  account_under_review: {
    title: "We cannot delete your account right now",
    body: "It is under review. To ask for it to be deleted, reply to our email or send a note through Settings, Report a problem, and an admin will handle it.",
  },

  // ---- 0038, the beta numbers ---------------------------------------------
  invalid_range: {
    title: "Check the dates",
    body: "Pick a start and an end date. The start must not be after the end, and the range can be at most two years.",
  },

  // ---- 0019 ---------------------------------------------------------------
  settings_missing: {
    title: "Ohun is temporarily unavailable",
    body: "Something is wrong with our configuration, not with your account. Please try again shortly.",
  },

  // ---- Not a database refusal at all -------------------------------------
  // The per-IP ceiling on status misses, applied by /join/[slug] itself. The
  // copy says nothing about what was being looked for, so a throttled walk
  // through slugs cannot tell a real one from a wrong one.
  rate_limited: {
    title: "Too many attempts",
    body: "Wait a few minutes, then open your invite link again. If you typed it by hand, check it against the message you were sent.",
  },

  // ---- Not a named exception ---------------------------------------------
  // create_campaign_link() lets a duplicate slug surface as the constraint
  // rather than inventing a code, so the app matches on the SQLSTATE here.
  duplicate_slug: {
    title: "That link already exists",
    body: "Another link is already using this slug. Pick a different one.",
  },
  not_authenticated: {
    title: "Your sign-in did not carry through",
    body: "Start again from your invite link and we will send a fresh sign-in email.",
  },
  unknown: {
    title: "Something went wrong",
    body: "Please try again. If it keeps happening, tell us what you were doing.",
  },
} as const;

export type ReferralErrorKey = keyof typeof REFERRAL_ERRORS;

export function isReferralErrorKey(
  value: string | undefined | null,
): value is ReferralErrorKey {
  return Boolean(value && value in REFERRAL_ERRORS);
}

/**
 * Turns whatever PostgREST returned into copy.
 *
 * Matches on the exception name first, then on the two SQLSTATEs that are not
 * named exceptions: 23505 from the slug unique constraint, and 28000 from a
 * call with no auth.uid(). Anything else is 'unknown' — never the raw database
 * message, which can name a constraint or a column.
 */
export function referralMessage(error: {
  code?: string | null;
  message?: string | null;
}): ReferralMessage {
  const name = error.message?.trim();

  if (isReferralErrorKey(name)) {
    return REFERRAL_ERRORS[name];
  }

  if (error.code === "23505") {
    return REFERRAL_ERRORS.duplicate_slug;
  }

  if (error.code === "28000") {
    return REFERRAL_ERRORS.not_authenticated;
  }

  return REFERRAL_ERRORS.unknown;
}

/**
 * The key rather than the copy, for the places that pass a failure through a
 * URL. docs/SECURITY.md: never show free text from a URL — a fixed key is
 * looked up on the other side, so nothing a caller supplies is rendered.
 */
export function referralErrorKey(error: {
  code?: string | null;
  message?: string | null;
}): ReferralErrorKey {
  const name = error.message?.trim();

  if (isReferralErrorKey(name)) return name;
  if (error.code === "23505") return "duplicate_slug";
  if (error.code === "28000") return "not_authenticated";

  return "unknown";
}
