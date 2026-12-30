import type { MetadataRoute } from "next";
import { SITE_URL } from "@/lib/site";

const origin = SITE_URL;

export default function robots(): MetadataRoute.Robots {
  return {
    rules: {
      userAgent: "*",
      allow: ["/", "/about", "/install"],
      disallow: ["/school", "/sign-in", "/api/"],
    },
    sitemap: `${origin}/sitemap.xml`,
  };
}
