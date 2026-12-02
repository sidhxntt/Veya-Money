/* Site-wide settings. Put the App Store link here once the listing is live; until then every download
   button scrolls to the download section at the foot of the page. */
export const APP_STORE_URL = "";
export const DOWNLOAD_HREF = APP_STORE_URL || "#download";
export const BRAND = "Veya Money";

/** The page's sections, in order: the hero's notch, the following bar and the phone menu all link these. */
export const SECTIONS: [string, string][] = [
  ["How it works", "#logs-itself"],
  ["Privacy", "#promises"],
  ["Plans", "#split"],
  ["Wren", "#wren"],
  ["FAQ", "#faq"],
];
