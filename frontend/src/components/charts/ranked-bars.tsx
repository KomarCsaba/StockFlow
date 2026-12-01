import { cn } from "@/lib/utils";

export interface RankedRow {
  key: string | number;
  label: React.ReactNode;
  sublabel?: React.ReactNode;
  value: number;
  display: string;
}

/**
 * Rangsorolt lista, minden felirat alatt arányos sávval: egyszerű HTML-ben
 * megvalósított top-N oszlopdiagram, így minden érték olvasható szövegként
 * jelenik meg, és semmi sem rejtőzik a hover mögött.
 */
export function RankedBars({ rows, empty = "Nincs adat a kiválasztott időszakban." }: { rows: RankedRow[]; empty?: string }) {
  if (rows.length === 0) {
    return <p className="rounded-lg border border-dashed p-6 text-center text-sm text-muted-foreground">{empty}</p>;
  }
  const max = Math.max(...rows.map((r) => r.value), 1);
  return (
    <ol className="flex flex-col gap-3">
      {rows.map((r) => (
        <li key={r.key} className="flex flex-col gap-1.5">
          <div className="flex items-baseline justify-between gap-3 text-sm">
            <span className="min-w-0 truncate">
              {r.label}
              {r.sublabel && <span className="ml-2 text-xs text-muted-foreground">{r.sublabel}</span>}
            </span>
            <span className="shrink-0 font-medium tabular-nums">{r.display}</span>
          </div>
          <div className="h-2 rounded-full bg-muted" aria-hidden>
            <div
              className={cn("h-2 rounded-full bg-chart-1")}
              style={{ width: `${Math.max((r.value / max) * 100, 1.5)}%` }}
            />
          </div>
        </li>
      ))}
    </ol>
  );
}
