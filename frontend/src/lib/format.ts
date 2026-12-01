const huf = new Intl.NumberFormat("hu-HU", { style: "currency", currency: "HUF", maximumFractionDigits: 0 });
const int = new Intl.NumberFormat("hu-HU");
const dateTime = new Intl.DateTimeFormat("hu-HU", { dateStyle: "medium", timeStyle: "short" });

/** Display only: the API sends money as decimal strings. */
export function formatHuf(value: string | number): string {
  return huf.format(Number(value));
}

export function formatQty(value: number, unit = "db"): string {
  return `${int.format(value)} ${unit}`;
}

export function formatDateTime(iso: string): string {
  return dateTime.format(new Date(iso));
}
