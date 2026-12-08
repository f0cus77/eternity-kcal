import { createRoot } from "react-dom/client";
import "@fontsource/geist-sans/400.css";
import "@fontsource/geist-sans/500.css";
import "@fontsource/geist-sans/600.css";
import "@fontsource/unbounded/600.css";
import "@fontsource/unbounded/700.css";
import App from "./App.tsx";
import { applyTheme, readThemeMode } from "./hooks/useTheme";
import "./index.css";

applyTheme(readThemeMode());

createRoot(document.getElementById("root")!).render(<App />);

// statický splash z index.html zmizí, až React vykreslí první snímek (intro na něj plynule naváže)
requestAnimationFrame(() => requestAnimationFrame(() => document.querySelector(".boot-splash")?.remove()));

if ("serviceWorker" in navigator && import.meta.env.PROD) {
  window.addEventListener("load", () => navigator.serviceWorker.register("/sw.js"));
}
