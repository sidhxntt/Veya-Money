import { defineConfig, loadEnv, type Plugin } from "vite";
import react from "@vitejs/plugin-react";

/**
 * Netlify's `_redirects`, written at build time so the API's address is one setting, VEYA_API_ORIGIN (set in
 * netlify.toml's [build.environment]). Group invite links (/invite/CODE) show the server's page
 * (server/src/lib/invitePage.ts), proxied so the link stays on this domain, the one the app is set to open.
 */
function redirects(env: Record<string, string>): Plugin {
  const api = (env.VEYA_API_ORIGIN ?? "").trim().replace(/\/+$/, "");
  return {
    name: "veya-redirects",
    apply: "build",
    generateBundle() {
      if (!api && env.NETLIFY) this.error("Set VEYA_API_ORIGIN (netlify.toml): invite links need the API's address");
      if (!api) this.warn("VEYA_API_ORIGIN is not set: this build's invite links won't show their page");
      const lines = [
        "# Written by vite.config.ts at build time. The legal pages are the site's own; invite pages are the API's.",
        "/legal/*  /index.html  200",
        ...(api ? [`/invite/*  ${api}/invite/:splat  200`] : []),
      ];
      this.emitFile({ type: "asset", fileName: "_redirects", source: lines.join("\n") + "\n" });
    },
  };
}

export default defineConfig(({ mode }) => ({ plugins: [react(), redirects(loadEnv(mode, ".", ""))] }));
