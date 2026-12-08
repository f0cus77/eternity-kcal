import { defineConfig, type Plugin } from "vite";
import react from "@vitejs/plugin-react-swc";
import { existsSync, readFileSync, writeFileSync } from "fs";
import path from "path";

// Každý build dostane vlastní verzi service workeru (__BUILD_ID__ v public/sw.js).
// Díky tomu appka po každém deployi pozná update a ukáže lištu „Nová verze“.
const swBuildId = (): Plugin => ({
  name: "sw-build-id",
  apply: "build",
  closeBundle() {
    const file = path.resolve(__dirname, "dist/sw.js");
    if (!existsSync(file)) return;
    const id = Date.now().toString(36);
    writeFileSync(file, readFileSync(file, "utf8").split("__BUILD_ID__").join(id));
  },
});

export default defineConfig({
  server: {
    host: "::",
    port: 8080,
    // OneDrive občas nepošle událost o změně souboru → bez pollingu Vite servíruje starý modul
    watch: { usePolling: true, interval: 300 },
  },
  plugins: [react(), swBuildId()],
  resolve: {
    alias: {
      "@": path.resolve(__dirname, "./src"),
    },
  },
});
