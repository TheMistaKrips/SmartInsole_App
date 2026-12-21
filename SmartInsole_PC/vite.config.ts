import { defineConfig } from "vite";

// Порт 1420 ждёт Tauri (tauri.conf.json → build.devUrl).
export default defineConfig({
  clearScreen: false,
  server: { port: 1420, strictPort: true, watch: { ignored: ["**/src-tauri/**"] } },
  build: { target: "es2022", outDir: "dist", emptyOutDir: true },
});
