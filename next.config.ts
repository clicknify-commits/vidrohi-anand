import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // Self-hosted builds (Docker / VPS) emit .next/standalone with a minimal
  // server.js. Vercel ignores this and uses its own output layout.
  output: "standalone",
  serverExternalPackages: ["sharp"],
  images: {
    remotePatterns: [{ protocol: "https", hostname: "*.supabase.co" }],
  },
};

export default nextConfig;
