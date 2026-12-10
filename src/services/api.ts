import { generateId } from "@/lib/generate-id";
import type { FoodItem, Macros } from "@/types/nutrition";

export type AmountUnit = "g" | "ml";
/** amount je v jednotce unit; per100g platí na 100 g nebo 100 ml podle unit */
export type AnalyzedFoodItem = FoodItem & { amount: number; unit: AmountUnit; per100g: Macros };

/** Server vrací jen název, gramy a na 100 g kcal, bílkoviny a sacharidy; porci dopočítá telefon. */
interface ApiItem {
  name: string;
  unit?: AmountUnit;
  grams: number;
  per100g: { kcal: number; protein: number; carbs: number };
}

type StreamLine =
  | { type: "item"; item: ApiItem }
  | { type: "done"; comment: string }
  | { type: "error"; error: string };

export interface AnalysisResult {
  items: AnalyzedFoodItem[];
  comment: string;
}

export interface AnalysisOptions {
  /** zavolá se pro každou položku hned, jak ji model dopíše */
  onItem?: (item: AnalyzedFoodItem) => void;
}

export class OfflineError extends Error {}

const toAnalyzedItem = (item: ApiItem): AnalyzedFoodItem => {
  const amount = item.grams || 100;
  const unit: AmountUnit = item.unit === "ml" ? "ml" : "g";
  const per100g: Macros = { kcal: item.per100g.kcal, protein: item.per100g.protein, carbs: item.per100g.carbs, fat: 0, fibre: 0, sugar: 0 };
  const factor = amount / 100;
  return {
    id: generateId(),
    name: item.name || "Rozpoznané jídlo",
    ...(unit === "ml" ? { ml: amount } : { grams: amount }),
    amount,
    unit,
    kcal: Math.round(per100g.kcal * factor),
    protein: Math.round(per100g.protein * factor * 10) / 10,
    carbs: Math.round(per100g.carbs * factor * 10) / 10,
    fat: 0,
    fibre: 0,
    sugar: 0,
    per100g,
  };
};

let warmedAt = 0;
/** Zahřeje serverovou funkci (bez volání AI), ať odeslání nečeká na studený start. Nejvýš jednou za minutu. */
export function warmUpAnalysis() {
  if (typeof navigator !== "undefined" && navigator.onLine === false) return;
  if (Date.now() - warmedAt < 60_000) return;
  warmedAt = Date.now();
  fetch("/api/analyze", { method: "GET", cache: "no-store" }).catch(() => { warmedAt = 0; });
}

const requestAnalysis = async (payload: object, { onItem }: AnalysisOptions = {}): Promise<AnalysisResult> => {
  if (typeof navigator !== "undefined" && navigator.onLine === false) {
    throw new OfflineError("Jsi offline. Analýza potřebuje internet.");
  }
  let response: Response;
  try {
    response = await fetch("/api/analyze", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
  } catch {
    throw new OfflineError("Spojení se nepovedlo. Zkontroluj internet.");
  }

  if (!response.ok) {
    const failure = await response.json().catch(() => null) as { error?: string } | null;
    throw new Error(failure?.error || "AI teď neodpovídá. Zkus to za chvíli.");
  }

  const items: AnalyzedFoodItem[] = [];
  let comment = "";
  const handle = (line: string) => {
    if (!line.trim()) return;
    let message: StreamLine;
    try { message = JSON.parse(line) as StreamLine; } catch { return; }
    if (message.type === "item") {
      const item = toAnalyzedItem(message.item);
      items.push(item);
      onItem?.(item);
    } else if (message.type === "done") {
      comment = message.comment;
    } else if (message.type === "error") {
      throw new Error(message.error);
    }
  };

  if (response.body) {
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let pending = "";
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      pending += decoder.decode(value, { stream: true });
      const lines = pending.split("\n");
      pending = lines.pop() ?? "";
      lines.forEach(handle);
    }
    handle(pending + decoder.decode());
  } else {
    (await response.text()).split("\n").forEach(handle);
  }

  if (!items.length) throw new Error("AI nic nerozpoznala. Zkus to popsat jinak.");
  return { items, comment };
};

const fileToBase64 = (file: Blob) => new Promise<string>((resolve, reject) => {
  const reader = new FileReader();
  reader.onload = () => resolve(String(reader.result).split(",")[1] || "");
  reader.onerror = () => reject(new Error("Fotku se nepodařilo načíst."));
  reader.readAsDataURL(file);
});

// 1024 px stačí na talíř: méně dat a méně obrazových tokenů. Etiketa s drobným písmem jde v 1600 px, ať AI přečte čísla.
const MAX_EDGE = 1024;
const LABEL_EDGE = 1600;

const prepareImage = async (file: File, mode: "food" | "label") => {
  try {
    const bitmap = await createImageBitmap(file);
    const longest = Math.max(bitmap.width, bitmap.height);
    const scale = Math.min(1, (mode === "label" ? LABEL_EDGE : MAX_EDGE) / longest);
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    const context = canvas.getContext("2d");
    if (!context) throw new Error("Canvas není dostupný.");
    context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();
    const quality = mode === "label" ? 0.8 : 0.72;
    const blob = await new Promise<Blob>((resolve, reject) => canvas.toBlob((value) => value ? resolve(value) : reject(new Error("Fotku se nepodařilo zmenšit.")), "image/jpeg", quality));
    return { data: await fileToBase64(blob), mimeType: "image/jpeg" };
  } catch {
    if (file.size > 4_000_000) throw new Error("Fotka je příliš velká. Zkus menší snímek.");
    return { data: await fileToBase64(file), mimeType: file.type || "image/jpeg" };
  }
};

export async function analyzeFood(text: string, options?: AnalysisOptions) {
  return requestAnalysis({ text, mode: "text" }, options);
}

export async function analyzeFoodPhoto(file: File, mode: "food" | "label", options?: AnalysisOptions) {
  const image = await prepareImage(file, mode);
  return requestAnalysis({ image, mode }, options);
}

export class NotFoundError extends Error {}

/** Čárový kód → položka z Open Food Facts (přes /api/barcode). Neznámý kód hodí NotFoundError. */
export async function lookupBarcode(code: string): Promise<AnalysisResult> {
  if (typeof navigator !== "undefined" && navigator.onLine === false) {
    throw new OfflineError("Jsi offline. Hledání kódu potřebuje internet.");
  }
  let response: Response;
  try {
    response = await fetch(`/api/barcode?code=${encodeURIComponent(code)}`);
  } catch {
    throw new OfflineError("Spojení se nepovedlo. Zkontroluj internet.");
  }
  const data = await response.json().catch(() => null) as { item?: ApiItem; comment?: string; error?: string; notFound?: boolean } | null;
  if (response.status === 404 || data?.notFound) throw new NotFoundError(data?.error || "Tenhle kód databáze nezná.");
  if (!response.ok || !data?.item) throw new Error(data?.error || "Kód se nepodařilo dohledat.");
  return { items: [toAnalyzedItem(data.item)], comment: data.comment || "" };
}
