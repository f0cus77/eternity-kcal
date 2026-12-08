import { useCallback, useEffect, useState } from "react";

export type ThemeMode = "system" | "dark" | "light";
export type Theme = "dark" | "light";

const KEY = "eternity:theme";
const THEME_COLORS = { dark: "#0E0D12", light: "#F5F3F7" };

export const readThemeMode = (): ThemeMode => {
  try {
    const value = localStorage.getItem(KEY);
    return value === "dark" || value === "light" ? value : "system";
  } catch {
    return "system";
  }
};

const resolve = (mode: ThemeMode): Theme =>
  mode === "system" ? (matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark") : mode;

export function applyTheme(mode: ThemeMode): Theme {
  const theme = resolve(mode);
  const root = document.documentElement;
  root.classList.toggle("dark", theme === "dark");
  root.classList.toggle("light", theme === "light");
  root.dataset.theme = theme;
  document.querySelector('meta[name="theme-color"]')?.setAttribute("content", THEME_COLORS[theme]);
  // iOS PWA: bílé písmo stavového řádku by na světlém podkladu zmizelo
  document.querySelector('meta[name="apple-mobile-web-app-status-bar-style"]')?.setAttribute("content", theme === "light" ? "default" : "black-translucent");
  return theme;
}

/** Tmavý/světlý vzhled. Dokud uživatel nepřepne, řídí se systémem. */
export function useTheme() {
  const [mode, setMode] = useState<ThemeMode>(readThemeMode);
  const [theme, setTheme] = useState<Theme>(() => resolve(readThemeMode()));

  useEffect(() => {
    setTheme(applyTheme(mode));
    if (mode !== "system") return;
    const query = matchMedia("(prefers-color-scheme: light)");
    const onChange = () => setTheme(applyTheme("system"));
    query.addEventListener("change", onChange);
    return () => query.removeEventListener("change", onChange);
  }, [mode]);

  const toggle = useCallback(() => {
    const next: Theme = theme === "dark" ? "light" : "dark";
    try { localStorage.setItem(KEY, next); } catch { /* jen pro tuto relaci */ }
    setMode(next);
  }, [theme]);

  return { theme, toggle };
}
