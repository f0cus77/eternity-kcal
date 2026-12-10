import { useEffect } from "react";

// Eternity má jen tmavý vzhled (světlý byl na iPhonu nečitelný a Matouš ho nepoužíval, 2026-12-10).
export type Theme = "dark";

const KEY = "eternity:theme";
const BG = "#1B1A1F";

export const readThemeMode = (): Theme => "dark";

export function applyTheme(_mode?: unknown): Theme {
  const root = document.documentElement;
  root.classList.add("dark");
  root.classList.remove("light");
  root.dataset.theme = "dark";
  document.querySelector('meta[name="theme-color"]')?.setAttribute("content", BG);
  document.querySelector('meta[name="apple-mobile-web-app-status-bar-style"]')?.setAttribute("content", "black-translucent");
  try { localStorage.removeItem(KEY); } catch { /* nic */ }
  return "dark";
}

export function useTheme() {
  useEffect(() => { applyTheme(); }, []);
  return { theme: "dark" as Theme };
}
