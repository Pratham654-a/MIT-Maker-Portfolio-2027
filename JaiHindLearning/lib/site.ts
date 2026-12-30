/**
 * Public origin used for canonical links, robots.txt and sitemap.xml.
 * Defaults to the local development origin. Set NEXT_PUBLIC_SITE_URL for a
 * private preview or an approved deployment. No production URL is embedded.
 */
export const SITE_URL = (process.env.NEXT_PUBLIC_SITE_URL ?? "http://localhost:3000").replace(/\/+$/, "");
