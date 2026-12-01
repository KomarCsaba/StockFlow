const huf = new Intl.NumberFormat("hu-HU", { style: "currency", currency: "HUF", maximumFractionDigits: 0 });
const int = new Intl.NumberFormat("hu-HU");
const dateTime = new Intl.DateTimeFormat("hu-HU", { dateStyle: "medium", timeStyle: "short" });

/** Csak megjelenítéshez: az API a pénzösszegeket decimális stringként küldi. */
export function formatHuf(value: string | number): string {
  return huf.format(Number(value));
}

export function formatQty(value: number, unit = "db"): string {
  return `${int.format(value)} ${unit}`;
}

export function formatDateTime(iso: string): string {
  return dateTime.format(new Date(iso));
}

const compactHuf = new Intl.NumberFormat("hu-HU", { notation: "compact", maximumFractionDigits: 1 });
const shortDate = new Intl.DateTimeFormat("hu-HU", { month: "short", day: "numeric", timeZone: "UTC" });
const longDate = new Intl.DateTimeFormat("hu-HU", { year: "numeric", month: "long", day: "numeric", timeZone: "UTC" });
const monthShort = new Intl.DateTimeFormat("hu-HU", { month: "short", timeZone: "UTC" });
const monthName = new Intl.DateTimeFormat("hu-HU", { year: "numeric", month: "long", timeZone: "UTC" });

/** Tengelyfeliratok: "1,2 M Ft". */
export function formatHufCompact(value: string | number): string {
  return `${compactHuf.format(Number(value))} Ft`;
}

/** YYYY-MM-DD formában kapott naptári nap (időzóna-eltolás nélkül). */
export function formatDay(ymd: string, style: "short" | "long" | "month" | "month-short" = "short"): string {
  const d = new Date(`${ymd}T00:00:00Z`);
  const f = { short: shortDate, long: longDate, month: monthName, "month-short": monthShort }[style];
  return f.format(d);
}
