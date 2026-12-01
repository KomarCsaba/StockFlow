import type { ApiError } from "@/lib/api/client";

interface ShortLine {
  sku: string;
  requested: number;
  available: number;
}

/** "Nincs elég szabad készlet: KEY-002 (kért: 5, szabad: 3)." from an insufficient_stock error. */
export function insufficientStockMessage(err: ApiError, where = "a raktárban"): string {
  const lines = (err.details as unknown as { lines?: ShortLine[] } | undefined)?.lines ?? [];
  if (!lines.length) return "Nincs elég szabad készlet.";
  return (
    `Nincs elég szabad készlet ${where}: ` +
    lines.map((s) => `${s.sku} (kért: ${s.requested}, szabad: ${Math.max(s.available, 0)})`).join(", ") +
    "."
  );
}

export const ORDER_EVENT_LABELS: Record<string, string> = {
  "order.created": "Létrehozva",
  "order.updated": "Módosítva",
  "order.confirmed": "Visszaigazolva, készlet lefoglalva",
  "order.fulfilling": "Komissiózás elindítva",
  "order.fulfilled": "Teljesítve, készlet kiadva",
  "order.cancelled": "Visszavonva",
};
