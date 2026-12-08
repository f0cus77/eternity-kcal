import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { RefreshCw, X } from "lucide-react";

// Lišta „Nová verze“. Po deployi se nový service worker nainstaluje na pozadí a čeká (public/sw.js).
// Ťuknutí → SKIP_WAITING → nový worker převezme stránku → reload rovnou do nové verze, bez restartu appky.
// Bez ťuknutí se nová verze projeví při dalším spuštění.
const CHECK_EVERY_MS = 15 * 60 * 1000;

export default function UpdatePrompt() {
  const [waiting, setWaiting] = useState<ServiceWorker | null>(null);
  const [dismissed, setDismissed] = useState(false);
  const [busy, setBusy] = useState(false);
  const requested = useRef(false);

  useEffect(() => {
    if (!import.meta.env.PROD || !("serviceWorker" in navigator)) return;
    const sw = navigator.serviceWorker;
    let registration: ServiceWorkerRegistration | null = null;
    let alive = true;

    const watch = (worker: ServiceWorker | null) => {
      if (!worker) return;
      const check = () => {
        // bez controlleru jde o první instalaci, ne o update
        if (alive && worker.state === "installed" && sw.controller) {
          setWaiting(worker);
          setDismissed(false);
        }
      };
      check();
      worker.addEventListener("statechange", check);
    };

    const onUpdateFound = () => watch(registration?.installing ?? null);
    const onControllerChange = () => {
      if (requested.current) window.location.reload();
    };
    // iOS appku z pozadí jen probudí, bez navigace → update hledat ručně
    const checkForUpdate = () => {
      if (document.visibilityState === "visible") registration?.update().catch(() => {});
    };

    sw.ready.then((reg) => {
      if (!alive) return;
      registration = reg;
      watch(reg.waiting);
      watch(reg.installing);
      reg.addEventListener("updatefound", onUpdateFound);
    });
    sw.addEventListener("controllerchange", onControllerChange);
    document.addEventListener("visibilitychange", checkForUpdate);
    const timer = window.setInterval(checkForUpdate, CHECK_EVERY_MS);

    return () => {
      alive = false;
      registration?.removeEventListener("updatefound", onUpdateFound);
      sw.removeEventListener("controllerchange", onControllerChange);
      document.removeEventListener("visibilitychange", checkForUpdate);
      window.clearInterval(timer);
    };
  }, []);

  const apply = () => {
    if (!waiting || busy) return;
    requested.current = true;
    setBusy(true);
    waiting.postMessage({ type: "SKIP_WAITING" });
    // pojistka, kdyby controllerchange nedorazil
    window.setTimeout(() => window.location.reload(), 2500);
  };

  return (
    <div className="update-anchor" aria-live="polite">
      <AnimatePresence>
        {waiting && !dismissed && (
          <motion.div className="toast" initial={{ opacity: 0, y: -14, scale: 0.96 }} animate={{ opacity: 1, y: 0, scale: 1 }} exit={{ opacity: 0, y: -8, scale: 0.98 }} transition={{ type: "spring", stiffness: 420, damping: 32 }}>
            <span>Nová verze je připravená.</span>
            <button type="button" onClick={apply} disabled={busy}><RefreshCw size={15} />{busy ? "Načítám" : "Aktualizovat"}</button>
            <button type="button" className="toast__close" aria-label="Později" onClick={() => setDismissed(true)}><X size={15} /></button>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
