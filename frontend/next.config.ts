import type { NextConfig } from "next";

// The browser only ever talks to this origin. /api/* is proxied to the Perl
// (Mojolicious) backend, so the session cookie stays same-origin and
// SameSite=Lax + CSRF tokens are enough to protect it.
const API_ORIGIN = process.env.STOCKFLOW_API_ORIGIN ?? "http://127.0.0.1:3001";

const nextConfig: NextConfig = {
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
