import { AnimatePresence, motion } from "framer-motion";
import { Undo2 } from "lucide-react";

/** id = zapsané jídlo, které Vrátit smaže; restore = smazané jídlo, které Vrátit vrátí */
export interface Notice { text: string; id: string; restore?: unknown }

/** Potvrzení akce s tlačítkem Vrátit (zápis jídla, nový cíl). */
export default function UndoToast({ notice, onUndo }: { notice: Notice | null; onUndo: () => void }) {
  return (
    <div className="toast-anchor" aria-live="polite">
      <AnimatePresence>
        {notice && (
          <motion.div key={notice.id} className="toast" initial={{ opacity: 0, y: 14, scale: 0.96 }} animate={{ opacity: 1, y: 0, scale: 1 }} exit={{ opacity: 0, y: 8, scale: 0.98 }} transition={{ type: "spring", stiffness: 420, damping: 32 }}>
            <span>{notice.text}</span>
            <button type="button" onClick={onUndo}><Undo2 size={15} />Vrátit</button>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
