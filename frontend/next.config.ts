import type { NextConfig } from "next";

// A böngésző kizárólag ezzel az originnel kommunikál. Az /api/* kéréseket a Perl
// (Mojolicious) backend felé proxyzzuk, így a session cookie same-origin marad,
// és a védelméhez elég a SameSite=Lax és a CSRF-token.
// A rewrite szabályok build időben rögzülnek, ezért a változót a `next build`
// előtt kell beállítani.
const API_ORIGIN = process.env.STOCKFLOW_API_ORIGIN ?? "http://127.0.0.1:3001";

const nextConfig: NextConfig = {
  // A Docker image a minimális standalone szervert tartalmazza.
  output: process.env.NEXT_OUTPUT === "standalone" ? "standalone" : undefined,
  cacheComponents: true,
  partialPrefetching: true,
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
  async rewrites() {
    return [{ source: "/api/:path*", destination: `${API_ORIGIN}/api/:path*` }];
  },
};

export default nextConfig;
