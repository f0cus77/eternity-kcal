// Most do nativní iOS vrstvy (ios/App/App/CapacitorView.swift). V prohlížeči nic nedělá:
// isNative() je false a appka používá své webové panely. V iOS appce se místo nich otevřou
// skutečné iOS 26 panely s Liquid Glass a hodnoty se uloží stejnou webovou logikou jako dřív.

import { Capacitor, registerPlugin, type PluginListenerHandle } from "@capacitor/core";

import { measureUnit } from "@/components/GramPicker";
import { strengthKcal } from "@/lib/activity";
import { dateKey } from "@/lib/format";
import type { PortionSource } from "@/lib/portion";
import { currentWeight, readProfile, recordWeight, writeProfile } from "@/lib/profile-storage";
import { useNutritionStore } from "@/store/useNutritionStore";

type SheetResult = { cancelled: boolean; value?: number; action?: "log" | "set"; kcal?: number; protein?: number; target?: number; weeks?: number };

interface EternityNativePlugin {
  present(options: Record<string, unknown>): Promise<SheetResult>;
  haptic(options: { style: "light" | "medium" | "soft" | "selection" | "success" | "error" }): Promise<void>;
  setBar(options: { visible: boolean; dark: boolean }): Promise<void>;
  addListener(event: "barTap", handler: (data: { id: "week" | "foods" }) => void): Promise<PluginListenerHandle>;
  addListener(event: "glassTap", handler: (data: { id: string }) => void): Promise<PluginListenerHandle>;
  setGlass(options: { items: GlassItem[]; visible: boolean; dark: boolean; dock?: Rect }): Promise<void>;
}

type Rect = { x: number; y: number; w: number; h: number };
type GlassItem = Rect & { id: string; kind: string; label?: string; sub?: string; icon?: string; on?: boolean };

const Native = registerPlugin<EternityNativePlugin>("EternityNative");

export const isNative = () => Capacitor.getPlatform() === "ios";
const dark = () => !document.documentElement.classList.contains("light");
const WEEK = 7 * 86400000;

const present = async (kind: string, data: Record<string, unknown>): Promise<SheetResult | null> => {
  try {
    const result = await Native.present({ kind, dark: dark(), ...data });
    return result.cancelled ? null : result;
  } catch {
    return null;
  }
};

export const haptic = (style: Parameters<EternityNativePlugin["haptic"]>[0]["style"] = "light") => {
  if (isNative()) Native.haptic({ style }).catch(() => undefined);
};

export const setNativeBar = (visible: boolean) => {
  if (isNative()) Native.setBar({ visible, dark: dark() }).catch(() => undefined);
};

export const onNativeBarTap = (handler: (id: "week" | "foods") => void) => {
  if (!isNative()) return () => undefined;
  const handle = Native.addListener("barTap", (data) => handler(data.id));
  return () => { handle.then((h) => h.remove()).catch(() => undefined); };
};

/** Cíle: stejné ukládání jako webový GoalsSheet. Vrací true, když se uložilo. */
export async function nativeGoals(): Promise<boolean> {
  const { goals, updateGoals } = useNutritionStore.getState();
  const profile = readProfile();
  const weight = currentWeight();
  const weeksLeft = profile?.target_date ? Math.max(1, Math.round((new Date(`${profile.target_date}T12:00:00`).getTime() - Date.now()) / WEEK)) : 12;
  const result = await present("goals", {
    kcal: goals.kcal,
    protein: goals.protein,
    target: profile?.target_weight_kg ?? undefined,
    weeks: weeksLeft,
    weight: weight ?? undefined,
    strengthKcal: strengthKcal(weight),
  });
  if (!result || !result.kcal || !result.protein) return false;
  if (result.target) {
    const weeks = Math.max(1, result.weeks ?? 12);
    writeProfile({
      weight_kg: profile?.weight_kg ?? weight ?? result.target,
      target_weight_kg: result.target,
      target_date: dateKey(new Date(Date.now() + weeks * WEEK)),
      goal: result.target < (weight ?? result.target) ? "lose_weight" : "gain_weight",
      created_at: profile?.created_at ?? new Date().toISOString(),
      tdee: profile?.tdee ?? result.kcal,
      daily_calorie_goal: result.kcal,
    });
  }
  updateGoals({ ...goals, kcal: result.kcal, protein: result.protein });
  return true;
}

/** Váha: vrací uloženou hodnotu, nebo null (zrušeno / plné úložiště). */
export async function nativeWeight(): Promise<number | null> {
  const result = await present("weight", { value: currentWeight() ?? 75 });
  if (!result?.value) return null;
  const rounded = Math.round(result.value * 10) / 10;
  if (!recordWeight(rounded)) { haptic("error"); return null; }
  return rounded;
}

/** Kroky: vrací nový počet, nebo null. */
export async function nativeSteps(current: number): Promise<number | null> {
  const result = await present("steps", { value: current, weight: currentWeight() ?? undefined });
  return result?.value === undefined ? null : result.value;
}

const GRAM_PRESETS = [50, 100, 150, 200, 250, 300];
const ML_PRESETS = [100, 200, 250, 330, 500];

/** Množství jídla – stejné rozsahy a kroky jako webový GramPicker. */
export async function nativeGrams(source: PortionSource, amount: number, actionLabel?: string): Promise<{ amount: number; log: boolean } | null> {
  const isGrams = source.unit === "grams";
  const pieces = source.servingLabel === "ks";
  const unit = isGrams ? measureUnit(source) : pieces ? "ks" : "×";
  const presets = isGrams
    ? [...new Set([...(source.measure === "ml" ? ML_PRESETS : GRAM_PRESETS), Math.round(source.baseGrams), Math.round(source.defaultAmount)])].filter((v) => v > 0).sort((a, b) => a - b)
    : Array.from({ length: source.maxServings ?? 4 }, (_, i) => i + 1);
  // makra na jednu jednotku množství (1 g/ml, nebo 1 porce/kus) – macrosFor je lineární
  const perUnit = isGrams ? 1 / Math.max(1, source.baseGrams) : 1;
  const result = await present("grams", {
    name: source.name,
    unit,
    value: amount,
    min: isGrams ? 5 : pieces ? 1 : 0.5,
    max: isGrams ? 2000 : pieces ? 20 : 10,
    step: isGrams ? 5 : pieces ? 1 : 0.5,
    presets,
    proteinPerUnit: source.per.protein * perUnit,
    kcalPerUnit: source.per.kcal * perUnit,
    gramsPerUnit: !isGrams && source.baseGrams ? source.baseGrams : undefined,
    actionLabel,
  });
  if (!result || result.value === undefined) return null;
  return { amount: Math.round(result.value * 10) / 10, log: result.action === "log" };
}

// ── Nativní Liquid Glass nad webovými tlačítky ──
// Tlačítka s atributem data-glass vykreslí iOS jako skutečné sklo (UIKit/SwiftUI) přímo ve scrollovací
// vrstvě WKWebView, takže scrollují s obsahem. Web je jen zneviditelní (zůstávají v layoutu) a klepnutí
// z nativního tlačítka přepošle na původní element. V prohlížeči se nic z toho nespouští.

let glassVisible = true;
let lastSent = "";
let scheduled = 0;

const collectGlass = (): GlassItem[] =>
  [...document.querySelectorAll<HTMLElement>("[data-glass]")]
    .filter((el) => el.getClientRects().length > 0 && !el.closest("[inert]"))
    .map((el) => {
      const r = el.getBoundingClientRect();
      const d = el.dataset;
      return {
        id: d.glass!, kind: d.glassKind ?? "pill",
        x: Math.round(r.left + window.scrollX), y: Math.round(r.top + window.scrollY), w: Math.round(r.width), h: Math.round(r.height),
        label: d.glassLabel, sub: d.glassSub, icon: d.glassIcon, on: d.glassOn === "true",
      };
    });

const syncGlass = () => {
  scheduled = 0;
  const dockEl = document.querySelector<HTMLElement>(".dock-anchor");
  const dr = dockEl?.getBoundingClientRect();
  const payload = { items: collectGlass(), visible: glassVisible, dark: dark(), dock: dr ? { x: dr.left, y: dr.top, w: dr.width, h: dr.height } : undefined };
  const json = JSON.stringify(payload);
  if (json === lastSent) return;
  lastSent = json;
  Native.setGlass(payload).catch(() => undefined);
};

const scheduleGlass = () => { if (!scheduled) scheduled = window.requestAnimationFrame(syncGlass); };

export const setGlassVisible = (visible: boolean) => {
  if (!isNative()) return;
  glassVisible = visible;
  scheduleGlass();
};

/** Spustí synchronizaci (jednou při startu appky). Vrací úklid. */
export function startNativeGlass(): () => void {
  if (!isNative()) return () => undefined;
  document.documentElement.classList.add("native-glass");
  const mutation = new MutationObserver(scheduleGlass);
  mutation.observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: ["data-glass-label", "data-glass-sub", "data-glass-on", "data-glass-icon", "class", "inert", "style"] });
  const resize = new ResizeObserver(scheduleGlass);
  resize.observe(document.body);
  // animace vstupu (framer-motion) mění polohy bez mutací DOM → krátké dorovnání
  const timer = window.setInterval(scheduleGlass, 300);
  window.addEventListener("resize", scheduleGlass);
  const tap = Native.addListener("glassTap", ({ id }) => {
    document.querySelector<HTMLElement>(`[data-glass="${CSS.escape(id)}"]`)?.click();
  });
  scheduleGlass();
  return () => {
    mutation.disconnect(); resize.disconnect(); window.clearInterval(timer);
    window.removeEventListener("resize", scheduleGlass);
    tap.then((h) => h.remove()).catch(() => undefined);
  };
}
