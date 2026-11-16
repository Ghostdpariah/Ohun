/**
 * A coarse browser and platform name from the User-Agent, for an error report.
 *
 * Why this exists: the scrub (scrub.ts) removes the request headers from every
 * event, and the User-Agent is one of them, so a report would otherwise say
 * nothing about the browser. A family name carries what is needed to see a
 * pattern ("only Opera Mini", "only inside Instagram") and none of what would
 * identify a person: no version, no device model, no build number.
 *
 * The order of the checks is the point. Most browsers on a phone say "Chrome"
 * and "Safari" somewhere in the string, so the specific names are tested first
 * and the generic ones last. An in-app browser (a web view inside Instagram,
 * TikTok or Facebook) is named separately on purpose: it is a different engine
 * configuration from the real browser, which is where a request that works in
 * the browser tab can fail.
 *
 * Pure and dependency-free, so it can be tested without a browser.
 */
export function browserFamily(userAgent: string): string {
  const ua = userAgent;

  if (/Instagram/i.test(ua)) return "Instagram in-app";
  if (/FBAN|FBAV|FB_IAB|FBIOS/i.test(ua)) return "Facebook in-app";
  if (/TikTok|musical_ly|BytedanceWebview/i.test(ua)) return "TikTok in-app";
  if (/Snapchat/i.test(ua)) return "Snapchat in-app";
  if (/Twitter/i.test(ua)) return "Twitter in-app";
  if (/LinkedInApp/i.test(ua)) return "LinkedIn in-app";
  if (/Opera Mini/i.test(ua)) return "Opera Mini";
  if (/UCBrowser|UCWEB/i.test(ua)) return "UC Browser";
  if (/SamsungBrowser/i.test(ua)) return "Samsung Internet";
  if (/EdgA|EdgiOS|Edg\//.test(ua)) return "Edge";
  if (/OPR\/|OPiOS|Opera/i.test(ua)) return "Opera";
  if (/Firefox|FxiOS/i.test(ua)) return "Firefox";
  if (/MiuiBrowser/i.test(ua)) return "Xiaomi Browser";
  if (/HuaweiBrowser/i.test(ua)) return "Huawei Browser";

  // Android's embedded web view says "; wv)". An iPhone's has no "Safari/"
  // token at all, which is the only thing that tells it from the real one.
  if (/; wv\)/.test(ua)) return "Android WebView";
  if (/iPhone|iPad|iPod/.test(ua) && !/Safari\//.test(ua)) return "iOS WebView";

  if (/CriOS|Chrome\//.test(ua)) return "Chrome";
  if (/Safari\//.test(ua)) return "Safari";

  return "Other";
}

/** The operating system family, as coarsely as the browser. */
export function osFamily(userAgent: string): string {
  const ua = userAgent;

  if (/iPhone|iPad|iPod/.test(ua)) return "iOS";
  if (/Android/.test(ua)) return "Android";
  if (/Windows/.test(ua)) return "Windows";
  if (/CrOS/.test(ua)) return "ChromeOS";
  // An iPad asking for the desktop site says Macintosh, so it lands here.
  if (/Macintosh|Mac OS X/.test(ua)) return "macOS";
  if (/Linux/.test(ua)) return "Linux";

  return "Other";
}
