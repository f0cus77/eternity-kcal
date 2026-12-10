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

type SheetResult = { cancelled: boolean; value?: number; action?: string; kcal?: number; protein?: number; target?: number; weeks?: number };

interface EternityNativePlugin {
  present(options: Record<string, unknown>): Promise<SheetResult>;
  haptic(options: { style: "light" | "medium" | "soft" | "selection" | "success" | "error" }): Promise<void>;
  setBar(options: { visible: boolean; dark: boolean }): Promise<void>;
  addListener(event: "barTap", handler: (data: { id: "week" | "foods" }) => void): Promise<PluginListenerHandle>;
  addListener(event: "glassTap", handler: (data: { id: string }) => void): Promise<PluginListenerHandle>;
  addListener(event: "quickLog", handler: (data: { mode: QuickLogMode }) => void): Promise<PluginListenerHandle>;
  syncToday(options: TodaySync): Promise<{ shared?: boolean }>;
  setGlass(options: { items: GlassItem[]; visible: boolean; dark: boolean; dock?: Rect }): Promise<void>;
  setMascot(options: MascotSync): Promise<void>;
  setLists(options: { lists: (Rect & { id: string; rows: ListRow[] })[]; visible: boolean }): Promise<void>;
  addListener(event: "listAction", handler: (data: { list: string; id: string; action: string }) => void): Promise<PluginListenerHandle>;
  addListener(event: "mascotTap" | "mascotIntroDone", handler: () => void): Promise<PluginListenerHandle>;
}

export type MascotSync = { mood: string; hidden: boolean; intro: boolean; eye?: Rect; feed: number };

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

// schované, dokud appka neřekne jinak (jinak by sklo na okamžik prosvitlo přes úvod)
let glassVisible = false;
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
  syncLists();
  if (json === lastSent) return;
  lastSent = json;
  Native.setGlass(payload).catch(() => undefined);
};

// ── Nativní seznamy Dnes a Rychle zapsat (swipe akce jako v Apple Music) ──
export type ListRow = { id: string; title: string; subtitle: string; badge: string; trailing?: string };
export const NATIVE_ROW_HEIGHT = 66;
const nativeLists = new Map<string, { rows: ListRow[]; onAction: (id: string, action: string) => void }>();
let lastLists = "";

/** iOS build s nativními seznamy (appka si je kreslí sama). */
export const hasNativeLists = () => typeof window !== "undefined" && (window as { __nativeLists?: boolean }).__nativeLists === true;

/** Zaregistruje řádky seznamu; web na jeho místě nechá prázdný blok s data-native-list. Vrací úklid. */
export function setNativeList(id: string, rows: ListRow[], onAction: (id: string, action: string) => void): () => void {
  nativeLists.set(id, { rows, onAction });
  scheduleGlass();
  return () => { nativeLists.delete(id); scheduleGlass(); };
}

const syncLists = () => {
  if (!hasNativeLists()) return;
  const lists = [...nativeLists.entries()].flatMap(([id, { rows }]) => {
    const el = document.querySelector<HTMLElement>(`[data-native-list="${id}"]`);
    if (!el || !rows.length || el.closest("[inert]")) return [];
    const r = el.getBoundingClientRect();
    return [{ id, rows, x: Math.round(r.left + window.scrollX), y: Math.round(r.top + window.scrollY), w: Math.round(r.width), h: Math.round(r.height) }];
  });
  const payload = { lists, visible: glassVisible };
  const json = JSON.stringify(payload);
  if (json === lastLists) return;
  lastLists = json;
  Native.setLists(payload).catch(() => undefined);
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
  const feel = (event: Event) => {
    if (!event.isTrusted) return;
    const target = (event.target as HTMLElement | null)?.closest("button, a, [role='button'], [role='tab'], label, input, select, textarea, summary");
    if (target && !(target as HTMLButtonElement).disabled) haptic(event.type === "change" ? "selection" : "light");
  };
  document.addEventListener("click", feel, true);
  document.addEventListener("change", feel, true);
  const listTap = Native.addListener("listAction", ({ list, id, action }) => nativeLists.get(list)?.onAction(id, action));
  const tap = Native.addListener("glassTap", ({ id }) => {
    document.querySelector<HTMLElement>(`[data-glass="${CSS.escape(id)}"]`)?.click();
  });
  scheduleGlass();
  return () => {
    mutation.disconnect(); resize.disconnect(); window.clearInterval(timer);
    window.removeEventListener("resize", scheduleGlass);
    document.removeEventListener("click", feel, true);
    document.removeEventListener("change", feel, true);
    tap.then((h) => h.remove()).catch(() => undefined);
    listTap.then((h) => h.remove()).catch(() => undefined);
  };
}

// ── Nativní okna Zapsat jídlo a Detail jídla ──
// Swift kreslí okno (skutečné Liquid Glass). Výpočty, AI analýza a ukládání zůstávají tady ve webu:
// AI požadavek přijde z nativního okna jako událost „analyze“, web ho pošle na /api/analyze (Gemini na Vercelu)
// a výsledek vrátí přes analysisResult. Ukládá se stejnými funkcemi jako ve webovém okně.

import { analyzeFood, analyzeFoodPhoto, lookupBarcode, NotFoundError, OfflineError, warmUpAnalysis, type AnalyzedFoodItem } from "@/services/api";
import { itemFrom, mealFromItems, sourceFromFood, sourceFromItem, sumMacros } from "@/lib/portion";
import { generateId } from "@/lib/generate-id";
import type { CustomFood, FoodItem, MealEntry } from "@/types/nutrition";

interface NativeBridgeExtra {
  analysisResult(options: Record<string, unknown>): Promise<void>;
  addListener(event: "analyze", handler: (data: { requestId: string; kind: "text" | "photo" | "barcode"; text?: string; base64?: string; code?: string; mode?: "food" | "label" }) => void): Promise<PluginListenerHandle>;
}
const Bridge = Native as unknown as NativeBridgeExtra & typeof Native;

/** Popis řádku pro nativní okno – stejné rozsahy a kroky jako webový GramPicker. */
export function lineSpec(source: PortionSource, amount: number) {
  const isGrams = source.unit === "grams";
  const pieces = source.servingLabel === "ks";
  const unit = isGrams ? measureUnit(source) : pieces ? "ks" : "×";
  const presets = isGrams
    ? [...new Set([...(source.measure === "ml" ? ML_PRESETS : GRAM_PRESETS), Math.round(source.baseGrams), Math.round(source.defaultAmount)])].filter((v) => v > 0).sort((a, b) => a - b)
    : Array.from({ length: source.maxServings ?? 4 }, (_, i) => i + 1);
  const perUnit = isGrams ? 1 / Math.max(1, source.baseGrams) : 1;
  return {
    key: source.key, name: source.name, unit, amount,
    min: isGrams ? 5 : pieces ? 1 : 0.5, max: isGrams ? 2000 : pieces ? 20 : 10, step: isGrams ? 5 : pieces ? 1 : 0.5,
    presets, proteinPerUnit: source.per.protein * perUnit, kcalPerUnit: source.per.kcal * perUnit,
  };
}

// koncepty z poslední AI analýzy (klíč řádku → zdroj), ať jde při uložení postavit jídlo stejně jako na webu
let drafts = new Map<string, PortionSource>();

const draftSource = (item: AnalyzedFoodItem): PortionSource => ({
  key: item.id, name: item.name, unit: "grams", ...(item.unit === "ml" ? { measure: "ml" as const } : {}),
  baseGrams: 100, per: item.per100g, defaultAmount: item.amount,
});

const base64ToFile = (base64: string) => {
  const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
  return new File([bytes], "foto.jpg", { type: "image/jpeg" });
};

/** Jednou při startu appky: obsluha AI požadavků z nativního okna. */
export function startNativeAnalysis(): () => void {
  if (!isNative()) return () => undefined;
  const handle = Bridge.addListener("analyze", async ({ requestId, kind, text, base64, code, mode }) => {
    try {
      const result = kind === "barcode" ? await lookupBarcode(code ?? "")
        : kind === "text" ? await analyzeFood(text ?? "")
        : await analyzeFoodPhoto(base64ToFile(base64 ?? ""), mode ?? "food");
      const sources = result.items.map(draftSource);
      drafts = new Map(sources.map((s) => [s.key, s]));
      await Bridge.analysisResult({ requestId, ok: true, comment: result.comment, lines: sources.map((s) => lineSpec(s, s.defaultAmount)) });
    } catch (reason) {
      await Bridge.analysisResult({
        requestId, ok: false, offline: reason instanceof OfflineError, notFound: reason instanceof NotFoundError,
        error: reason instanceof Error ? reason.message : "Analýza se nepovedla.",
      });
    }
  });
  return () => { handle.then((h) => h.remove()).catch(() => undefined); };
}

type ComposeResult = SheetResult & {
  amounts?: Record<string, number>; comment?: string; key?: string; amount?: number;
  name?: string; grams?: number; kcalValue?: number; proteinValue?: number;
};

/** Zapsat jídlo – nativní okno. Vrací uložené jídlo, nebo null. */
export async function nativeCompose(customFoods: CustomFood[], onSave: (meal: MealEntry) => void | Promise<void>, start?: QuickLogMode): Promise<MealEntry | null> {
  warmUpAnalysis();
  const saved = customFoods.map(sourceFromFood);
  const result = (await present("compose", { saved: saved.map((s) => lineSpec(s, s.defaultAmount)), ...(start ? { start } : {}) })) as ComposeResult | null;
  if (!result) return null;
  const today = dateKey(new Date());
  let items: FoodItem[] = [];
  let note = "";
  if (result.action === "drafts" && result.amounts) {
    items = Object.entries(result.amounts).flatMap(([key, amount]) => { const s = drafts.get(key); return s ? [itemFrom(s, amount)] : []; });
    note = result.comment ?? "";
  } else if (result.action === "saved" && result.key && result.amount) {
    const s = saved.find((x) => x.key === result.key);
    if (s) { items = [itemFrom(s, result.amount)]; note = "Z uložených jídel"; }
  } else if (result.action === "manual") {
    items = [{
      id: generateId(), name: result.name?.trim() || "Jídlo", grams: result.grams || undefined,
      kcal: Math.round(result.kcalValue ?? 0), protein: Math.round((result.proteinValue ?? 0) * 10) / 10,
      carbs: 0, fat: 0, fibre: 0, sugar: 0,
    }];
    note = "Zapsáno ručně";
  }
  if (!items.length) return null;
  const meal = mealFromItems(items, today, note);
  await onSave(meal);
  return meal;
}

/** Detail jídla – nativní okno. Akce provádějí stejné funkce jako webový detail. */
export async function nativeMealDetail(meal: MealEntry, handlers: {
  update: (meal: MealEntry) => void | Promise<void>;
  remove: (id: string) => void | Promise<void>;
  saveFood: (food: CustomFood) => void | Promise<void>;
  copy: (meal: MealEntry) => void | Promise<void>;
}, title: string): Promise<void> {
  const lines = meal.items.map((item) => ({ id: item.id, source: sourceFromItem(item) }));
  const when = new Date(meal.timestamp).toLocaleString("cs-CZ", { weekday: "long", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" });
  const result = (await present("meal", {
    title, subtitle: when, comment: meal.comment ?? "", isToday: meal.date === dateKey(new Date()),
    lines: lines.map(({ id, source }) => ({ ...lineSpec(source, source.defaultAmount), key: id })),
  })) as (SheetResult & { amounts?: Record<string, number>; name?: string }) | null;
  if (!result) return;
  const amountOf = (id: string, fallback: number) => result.amounts?.[id] ?? fallback;
  const items = lines.map(({ id, source }) => ({ ...itemFrom(source, amountOf(id, source.defaultAmount)), id }));
  switch (result.action) {
    case "save": await handlers.update({ ...meal, items, total: sumMacros(items) }); break;
    case "copy": await handlers.copy(meal); break;
    case "delete": await handlers.remove(meal.id); break;
    case "saveFood": {
      const total = sumMacros(items);
      const grams = lines.reduce((sum, { id, source }) => sum + (source.unit === "grams" && source.measure !== "ml" ? amountOf(id, source.defaultAmount) : 0), 0);
      await handlers.saveFood({
        id: generateId(), name: (result.name ?? title).trim() || title, macrosPerServing: total,
        unit: grams > 0 ? "grams" : "serving", servingGrams: grams > 0 ? Math.round(grams) : undefined, maxServings: grams > 0 ? undefined : 4,
      });
      break;
    }
  }
}

// ── Widgety, rychlý zápis a připomínky ──
// Web po každé změně dneška pošle součty do nativu: ten je zapíše pro widget (App Group) a přeplánuje
// připomínky „zapiš jídlo“ (termín se přeskočí, když jídlo přibylo krátce před ním).

export type QuickLogMode = "text" | "photo" | "label";

export interface TodaySync {
  date: string;
  kcal: number;
  kcalGoal: number;
  protein: number;
  proteinGoal: number;
  lastMealAt?: number;
  reminders?: boolean;
}

let lastToday = "";
export function syncNativeToday(data: TodaySync) {
  if (!isNative()) return;
  const json = JSON.stringify(data);
  if (json === lastToday) return;
  lastToday = json;
  Native.syncToday(data).catch(() => undefined);
}

/** Klepnutí na widget Rychle zapsat nebo na připomínku → handler otevře zápis jídla v daném režimu. */
export function onQuickLog(handler: (mode: QuickLogMode) => void): () => void {
  if (!isNative()) return () => undefined;
  const handle = Native.addListener("quickLog", ({ mode }) => handler(mode));
  return () => { handle.then((h) => h.remove()).catch(() => undefined); };
}

/** Nové vlastní jídlo – nativní okno. Vrací hodnoty z formuláře, ukládá volající. */
export async function nativeNewFood(): Promise<{ name: string; unit: "grams" | "serving"; servingGrams: number; protein: number; kcal: number; carbs: number; fat: number } | null | "unsupported"> {
  let result: Record<string, unknown>;
  try { result = (await Native.present({ kind: "newFood", dark: dark() })) as Record<string, unknown>; } catch { return "unsupported"; }
  // starší nainstalovaná verze appky okno nezná → volající ukáže webový formulář
  if (typeof result.error === "string" && result.error.startsWith("Neznámý panel")) return "unsupported";
  if (result.cancelled || typeof result.name !== "string" || !result.name.trim()) return null;
  const n = (key: string) => (typeof result[key] === "number" ? (result[key] as number) : 0);
  return { name: result.name.trim(), unit: result.unit === "serving" ? "serving" : "grams", servingGrams: n("servingGrams"), protein: n("protein"), kcal: n("kcal"), carbs: n("carbs"), fat: n("fat") };
}


/** Nativní maskot (iOS appka od verze s nativním maskotem). false = starší build, web kreslí svého. */
export async function syncNativeMascot(state: MascotSync): Promise<boolean> {
  if (!isNative()) return false;
  try { await Native.setMascot(state); return true; } catch { return false; }
}

export function onNativeMascot(event: "mascotTap" | "mascotIntroDone", handler: () => void): () => void {
  if (!isNative()) return () => undefined;
  const handle = Native.addListener(event, handler);
  return () => { handle.then((h) => h.remove()).catch(() => undefined); };
}

/** iOS build s nativním maskotem: appka sama kreslí maskota i spouštěcí obrazovku. */
export const hasNativeMascot = () => typeof window !== "undefined" && (window as { __nativeMascot?: boolean }).__nativeMascot === true;
