export const THEME_STORAGE_KEY = "ohun-theme";

/** What the person picked in Settings. */
export type ThemeChoice = "light" | "dark" | "system";

/** What is actually painted on screen. */
export type ResolvedTheme = "light" | "dark";

/**
 * What somebody who has never chosen gets: the theme follows the device.
 *
 * It is a CHOICE called "system", not a fallback to light. Settings shows System
 * selected for anybody with nothing stored, and a stored light or dark is never
 * touched. The inline script below reads this same constant, so the paint
 * before React loads and the state after it cannot disagree about the default.
 */
export const DEFAULT_THEME: ThemeChoice = "system";

export const THEME_CHOICES: ThemeChoice[] = ["light", "dark", "system"];

export function isThemeChoice(value: unknown): value is ThemeChoice {
  return value === "light" || value === "dark" || value === "system";
}

export function resolveTheme(
  choice: ThemeChoice,
  systemPrefersDark: boolean,
): ResolvedTheme {
  if (choice === "system") return systemPrefersDark ? "dark" : "light";
  return choice;
}

/**
 * Runs before first paint so a dark-mode visitor never sees a white flash.
 * Kept as a string because it has to be inlined into <head>.
 *
 * Reading storage and asking the device are separate steps, each guarded on its
 * own. They have to be: with a default of "system", a browser that refuses
 * storage (private mode, blocked site data) must still follow the device, and a
 * single try around both would have left such a visitor on the light palette
 * from the stylesheet until React loaded.
 */
export const themeInitScript = `
(function(){try{
  var key=${JSON.stringify(THEME_STORAGE_KEY)};
  var stored=null;
  try{stored=localStorage.getItem(key);}catch(e){}
  var choice=(stored==='light'||stored==='dark'||stored==='system')?stored:${JSON.stringify(DEFAULT_THEME)};
  var dark=false;
  try{dark=choice==='dark'||(choice==='system'&&window.matchMedia('(prefers-color-scheme: dark)').matches);}catch(e){}
  var root=document.documentElement;
  root.setAttribute('data-theme',dark?'dark':'light');
  root.style.colorScheme=dark?'dark':'light';
}catch(e){}})();
`.trim();
