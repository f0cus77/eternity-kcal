// AI analýza jídla (text i fotka) přes Gemini Interactions API se streamováním.
// Odpověď jde do telefonu jako NDJSON: každá hotová položka hned, jak ji model dopíše,
// na konci komentář. GET jen zahřeje funkci (bez volání AI), aby odeslání nečekalo na studený start.
const GEMINI_ENDPOINT = "https://generativelanguage.googleapis.com/v1beta/interactions";
const DEFAULT_MODEL = "gemini-3.8-flash";
const API_REVISION = "2026-05-20";
const MAX_TEXT_LENGTH = 2_000;
const MAX_IMAGE_BASE64_LENGTH = 5_500_000;
const MAX_ITEMS = 12;

// Jen to, co appka opravdu používá: název, gramy a na 100 g kcal, bílkoviny a sacharidy.
// Porci dopočítá telefon – méně výstupních tokenů = rychlejší odpověď. Položky jsou ve schématu
// před komentářem, aby se streamovaly jako první.
const responseSchema = {
  type: "object",
  properties: {
    items: {
      type: "array",
      minItems: 1,
      maxItems: MAX_ITEMS,
      items: {
        type: "object",
        properties: {
          name: { type: "string" },
          unit: { type: "string", enum: ["g", "ml"] },
          grams: { type: "number", minimum: 1 },
          per100g: {
            type: "object",
            properties: {
              kcal: { type: "number", minimum: 0 },
              protein: { type: "number", minimum: 0 },
              carbs: { type: "number", minimum: 0 },
            },
            required: ["kcal", "protein", "carbs"],
          },
        },
        required: ["name", "unit", "grams", "per100g"],
      },
    },
    comment: { type: "string" },
  },
  required: ["items", "comment"],
};

const nutritionPrompt = (mode, text) => {
  const source = mode === "label"
    ? "Na obrázku je nutriční etiketa nebo obal. Přepiš hodnoty na 100 g (u nápojů a tekutin na 100 ml) co nejpřesněji. Jako grams použij objem nebo hmotnost balení či porce přesně tak, jak je vytištěná na obalu (např. 330 ml nebo 332 ml); když na fotce není, použij 100."
    : mode === "photo"
      ? "Na obrázku je jídlo nebo pití. Rozpoznej jednotlivé viditelné složky a realisticky odhadni jejich hmotnost v gramech. Když je vidět obal s vytištěným objemem nebo hmotností balení (např. plechovka 330 ml), použij přesně toto číslo."
      : `Uživatel česky popsal jídlo takto: ${JSON.stringify(text)}. Rozděl jej na jednotlivé položky, použij uvedené hmotnosti a chybějící porce realisticky odhadni.`;

  return [
    "Jsi přesný nástroj pro zápis jídla do české kalorické aplikace.",
    source,
    "Pro každou položku vrať název, jednotku unit ('g' nebo 'ml'), množství porce v této jednotce (pole grams) a hodnoty na 100 g nebo 100 ml v téže jednotce (pole per100g): kcal, bílkoviny a sacharidy. Nic dalšího nepočítej.",
    "Nápoje a tekutiny, jejichž obal nebo etiketa uvádí hodnoty na 100 ml, vrať s unit 'ml': do grams dej objem v ml přesně podle obalu (332 ml zůstává 332, nezaokrouhluj na 330 a nepřepočítávej na gramy přes hustotu) a per100g vyplň hodnotami na 100 ml. Nikdy nepřeváděj mililitry na gramy. Ostatní položky vrať s unit 'g'.",
    "Pracuj pro uživatele žijícího v Česku. U běžných neznačkových potravin preferuj českou databázi složení potravin a středoevropské hodnoty, ne americké tabulky.",
    "Sacharidy jsou využitelné sacharidy (evropské značení). U vajec počítej podle české velikosti S/M/L a pokud velikost chybí, předpokládej vejce M. Vždy rozliš syrový a tepelně upravený stav.",
    "U balených potravin a fotografie etikety mají hodnoty z etikety přednost před databázovým odhadem.",
    "Názvy položek vrať česky. Nevymýšlej neviditelné suroviny. U nejistého odhadu to stručně přiznej v českém komentáři pod 100 znaků.",
  ].join("\n");
};

const clamp = (value, max) => Math.min(max, Math.max(0, Number(value) || 0));
const round = (value, decimals = 1) => {
  const factor = 10 ** decimals;
  return Math.round(value * factor) / factor;
};

const normalizeItem = (item) => ({
  name: String(item?.name || "Rozpoznané jídlo").slice(0, 80),
  unit: item?.unit === "ml" ? "ml" : "g",
  grams: Math.max(1, Math.min(5_000, Math.round(Number(item?.grams) || 100))),
  per100g: {
    kcal: Math.round(clamp(item?.per100g?.kcal, 1_000)),
    protein: round(clamp(item?.per100g?.protein, 100)),
    carbs: round(clamp(item?.per100g?.carbs, 100)),
  },
});

/** Z rozepsaného JSON vytáhne všechny už uzavřené objekty v poli "items". */
function completedItems(json) {
  const key = json.indexOf('"items"');
  if (key === -1) return [];
  const open = json.indexOf("[", key);
  if (open === -1) return [];
  const found = [];
  let depth = 0;
  let start = -1;
  let inString = false;
  let escaped = false;
  for (let i = open + 1; i < json.length; i++) {
    const ch = json[i];
    if (inString) {
      if (escaped) escaped = false;
      else if (ch === "\\") escaped = true;
      else if (ch === '"') inString = false;
      continue;
    }
    if (ch === '"') inString = true;
    else if (ch === "{") { if (depth === 0) start = i; depth += 1; }
    else if (ch === "}") {
      depth -= 1;
      if (depth === 0 && start !== -1) {
        try { found.push(JSON.parse(json.slice(start, i + 1))); } catch { /* ještě neúplné */ }
        start = -1;
      }
    } else if (ch === "]" && depth === 0) break;
  }
  return found;
}

const textFromEnvelope = (payload) => {
  if (typeof payload?.output_text === "string") return payload.output_text;
  for (const output of payload?.outputs || payload?.steps || []) {
    if (output?.type === "text" && typeof output.text === "string") return output.text;
    for (const content of output?.content || []) {
      if (content?.type === "text" && typeof content.text === "string") return content.text;
    }
  }
  return payload?.candidates?.[0]?.content?.parts?.find((part) => typeof part?.text === "string")?.text || "";
};

const parseJson = (text) => {
  const cleaned = text.trim().replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/, "");
  return JSON.parse(cleaned);
};

export default async function handler(request, response) {
  response.setHeader("Cache-Control", "no-store");

  // zahřátí: appka pošle GET při otevření okna, funkce je pak při odeslání připravená
  if (request.method === "GET" || request.method === "HEAD") return response.status(204).end();
  if (request.method !== "POST") {
    response.setHeader("Allow", "GET, POST");
    return response.status(405).json({ error: "Použij POST." });
  }

  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) return response.status(503).json({ error: "AI analýza zatím není nakonfigurovaná." });

  const body = request.body || {};
  const text = typeof body.text === "string" ? body.text.trim().slice(0, MAX_TEXT_LENGTH) : "";
  const mode = body.mode === "label" ? "label" : body.image ? "photo" : "text";
  const imageData = typeof body.image?.data === "string" ? body.image.data : "";
  const mimeType = typeof body.image?.mimeType === "string" ? body.image.mimeType : "image/jpeg";

  if (!text && !imageData) return response.status(400).json({ error: "Chybí popis nebo fotka jídla." });
  if (imageData.length > MAX_IMAGE_BASE64_LENGTH) return response.status(413).json({ error: "Fotka je příliš velká." });
  if (imageData && !/^image\/(jpeg|jpg|png|webp|heic|heif)$/i.test(mimeType)) {
    return response.status(415).json({ error: "Tento formát obrázku není podporovaný." });
  }

  const input = [{ type: "text", text: nutritionPrompt(mode, text) }];
  if (imageData) input.push({ type: "image", data: imageData, mime_type: mimeType });

  let gemini;
  try {
    gemini = await fetch(GEMINI_ENDPOINT, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey, "Api-Revision": API_REVISION },
      body: JSON.stringify({
        model: process.env.GEMINI_MODEL || DEFAULT_MODEL,
        input,
        stream: true,
        response_format: { type: "text", mime_type: "application/json", schema: responseSchema },
      }),
    });
  } catch (error) {
    console.error("Gemini unreachable", error instanceof Error ? error.message : error);
    return response.status(502).json({ error: "AI se nepodařilo zastihnout. Zkus to znovu." });
  }

  if (!gemini.ok) {
    const raw = await gemini.text().catch(() => "");
    console.error("Gemini request failed", gemini.status, raw.slice(0, 500));
    const limited = gemini.status === 429;
    return response.status(limited ? 429 : 502).json({ error: limited ? "AI má právě vyčerpaný limit. Zkus to za chvíli." : "AI analýza se nepodařila. Zkus to znovu." });
  }

  // od teď streamujeme: chyby už jdou v proudu jako {"type":"error"}
  response.statusCode = 200;
  response.setHeader("Content-Type", "application/x-ndjson; charset=utf-8");
  response.setHeader("X-Accel-Buffering", "no");
  const send = (payload) => response.write(`${JSON.stringify(payload)}\n`);

  let output = "";
  let envelope = null;
  let sent = 0;
  const emitReady = () => {
    const items = completedItems(output);
    while (sent < Math.min(items.length, MAX_ITEMS)) send({ type: "item", item: normalizeItem(items[sent++]) });
  };

  try {
    const isStream = (gemini.headers.get("content-type") || "").includes("event-stream");
    if (isStream && gemini.body) {
      const reader = gemini.body.getReader();
      const decoder = new TextDecoder();
      let pending = "";
      let finished = false;
      while (!finished) {
        const { value, done } = await reader.read();
        if (done) break;
        pending += decoder.decode(value, { stream: true });
        const lines = pending.split(/\r?\n/);
        pending = lines.pop() ?? "";
        for (const line of lines) {
          if (!line.startsWith("data:")) continue;
          const data = line.slice(5).trim();
          if (!data) continue;
          if (data === "[DONE]") { finished = true; break; }
          let event;
          try { event = JSON.parse(data); } catch { continue; }
          if (event?.event_type === "error" || event?.error) throw new Error(event?.error?.message || "Gemini stream error");
          const delta = event?.delta;
          if (delta?.type === "text" && typeof delta.text === "string") {
            output += delta.text;
            emitReady();
          } else if (event?.interaction) {
            envelope = event.interaction;
          }
        }
      }
    } else {
      // proud nepřišel (jiná revize API) – zpracovat jako celou odpověď
      envelope = JSON.parse(await gemini.text());
    }

    if (!output && envelope) output = textFromEnvelope(envelope);
    const parsed = parseJson(output);
    const items = Array.isArray(parsed?.items) ? parsed.items.slice(0, MAX_ITEMS) : [];
    while (sent < items.length) send({ type: "item", item: normalizeItem(items[sent++]) });
    if (!sent) throw new Error("Gemini returned no nutrition items");
    send({ type: "done", comment: String(parsed?.comment || "AI odhad – gramy můžeš upravit.").slice(0, 160) });
  } catch (error) {
    console.error("Nutrition analysis failed", error instanceof Error ? error.message : "Unknown error");
    send({ type: "error", error: sent ? "Odpověď se přerušila. Zkus to znovu." : "AI odpověď se nepodařilo zpracovat. Zkus to znovu." });
  }
  response.end();
}
