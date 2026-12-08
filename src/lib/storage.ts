// Jedno místo pro čtení a zápis trvalých dat. Normálně localStorage; v demo režimu (?demo=…) paměť
// naplněná ukázkovými daty – uživatelova data v localStorage se v demu nikdy nečtou ani nepřepíšou.
import { demoMode, demoSeed } from "@/lib/demo";

type KV = Pick<Storage, "getItem" | "setItem" | "removeItem">;

function memoryStorage(seed: Record<string, string>, failWrites: boolean): KV {
  const map = new Map(Object.entries(seed));
  return {
    getItem: (key) => map.get(key) ?? null,
    setItem: (key, value) => {
      // ?fail=storage simuluje plné úložiště (QuotaExceededError) pro screenshot chybového stavu
      if (failWrites) throw new DOMException("Úložiště je plné", "QuotaExceededError");
      map.set(key, value);
    },
    removeItem: (key) => { map.delete(key); },
  };
}

const mode = demoMode();
const failWrites = typeof location !== "undefined" && new URLSearchParams(location.search).get("fail") === "storage";

export const kv: KV = mode
  ? memoryStorage(demoSeed(mode), failWrites)
  : {
    getItem: (key) => { try { return localStorage.getItem(key); } catch { return null; } },
    setItem: (key, value) => localStorage.setItem(key, value),
    removeItem: (key) => { try { localStorage.removeItem(key); } catch { /* nic */ } },
  };

// ── chyba zápisu (plné úložiště, soukromý režim) → appka ukáže inline hlášku, data v paměti zůstanou ──
type Listener = () => void;
const listeners = new Set<Listener>();
let failed = false;

export const storageFailed = () => failed;
export function subscribeStorageError(listener: Listener) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}
const setFailed = (value: boolean) => {
  if (failed === value) return;
  failed = value;
  listeners.forEach((listener) => listener());
};

/** Zápis, který nikdy nevyhodí výjimku. Vrací, jestli se povedl. */
export function safeSet(key: string, value: string): boolean {
  try {
    kv.setItem(key, value);
    setFailed(false);
    return true;
  } catch {
    setFailed(true);
    return false;
  }
}
