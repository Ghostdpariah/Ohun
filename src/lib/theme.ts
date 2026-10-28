export const THEME_STORAGE_KEY = "ohun-theme";

/** What the person picked in Settings. */
export type ThemeChoice = "light" | "dark" | "system";

/** What is actually painted on screen. */
export type ResolvedTheme = "light" | "dark";

/** Light is the default, per the design README. */
export const DEFAULT_THEME: ThemeChoice = "light";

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
 */
export const themeInitScript = `
(function(){try{
  var key=${JSON.stringify(THEME_STORAGE_KEY)};
  var stored=localStorage.getItem(key);
  var choice=(stored==='light'||stored==='dark'||stored==='system')?stored:'light';
  var dark=choice==='dark'||(choice==='system'&&window.matchMedia('(prefers-color-scheme: dark)').matches);
  var root=document.documentElement;
  root.setAttribute('data-theme',dark?'dark':'light');
  root.style.colorScheme=dark?'dark':'light';
}catch(e){}})();
`.trim();
