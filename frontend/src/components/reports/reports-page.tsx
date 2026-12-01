"use client";

import { Download, TriangleAlert } from "lucide-react";
import { useState } from "react";

import { RankedBars } from "@/components/charts/ranked-bars";
import { RevenueChart } from "@/components/charts/revenue-chart";
import { Change } from "@/components/dashboard/dashboard-view";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useApi } from "@/hooks/use-api";
import { ApiError } from "@/lib/api/client";
import { errorMessage } from "@/lib/api/errors";
import { formatDay, formatHuf, formatQty } from "@/lib/format";
import { cn } from "@/lib/utils";
import type { InventoryReport, SalesReport, Warehouse } from "@/types/api";

type Preset = "30" | "90" | "365" | "custom";
const ALL = "all";

export function ReportsPage() {
  const [preset, setPreset] = useState<Preset>("90");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [warehouse, setWarehouse] = useState(ALL);
  const [showTable, setShowTable] = useState(false);

  // Az előre beállított időszakoknál a dátumot az API határozza meg (ő tudja, mi a
  // „ma” budapesti idő szerint); csak az egyéni tartomány küld konkrét dátumokat.
  const params = new URLSearchParams();
  if (preset === "custom") {
    if (from) params.set("date_from", from);
    if (to) params.set("date_to", to);
  } else {
    params.set("days", preset);
  }
  if (warehouse !== ALL) params.set("warehouse_id", warehouse);

  const sales = useApi<{ data: SalesReport }>(`/reports/sales?${params}`);
  const inventory = useApi<{ data: InventoryReport }>("/reports/inventory");
  const warehouses = useApi<{ data: Warehouse[] }>("/warehouses");
  const s = sales.data?.data;
  const inv = inventory.data?.data;
  const rangeErrors = sales.error instanceof ApiError ? (sales.error.details ?? {}) : {};
  const exportQuery = s
    ? new URLSearchParams({
        date_from: s.period.date_from,
        date_to: s.period.date_to,
        ...(warehouse !== ALL ? { warehouse_id: warehouse } : {}),
      })
    : null;

  return (
    <div className="flex flex-col gap-6">
      <div className="flex flex-col gap-3 lg:flex-row lg:items-end">
        <div className="flex flex-col gap-2">
          <Label>Időszak</Label>
          <div className="flex rounded-md border p-0.5" role="group" aria-label="Időszak">
            {(
              [
                ["30", "30 nap"],
                ["90", "90 nap"],
                ["365", "12 hónap"],
                ["custom", "Egyedi"],
              ] as [Preset, string][]
            ).map(([p, label]) => (
              <button
                key={p}
                type="button"
                aria-pressed={preset === p}
                onClick={() => {
                  setPreset(p);
                  if (p === "custom" && s && !from) {
                    setFrom(s.period.date_from);
                    setTo(s.period.date_to);
                  }
                }}
                className={cn(
                  "rounded px-3 py-1.5 text-sm transition-colors",
                  preset === p ? "bg-primary font-medium text-primary-foreground" : "text-muted-foreground hover:text-foreground",
                )}
              >
                {label}
              </button>
            ))}
          </div>
        </div>
        {preset === "custom" && (
          <div className="flex gap-2">
            <div className="flex flex-col gap-2">
              <Label htmlFor="rep-from">Kezdete</Label>
              <Input id="rep-from" type="date" value={from} onChange={(e) => setFrom(e.target.value)} className="w-40" aria-invalid={Boolean(rangeErrors.date_from) || undefined} />
            </div>
            <div className="flex flex-col gap-2">
              <Label htmlFor="rep-to">Vége</Label>
              <Input id="rep-to" type="date" value={to} onChange={(e) => setTo(e.target.value)} className="w-40" aria-invalid={Boolean(rangeErrors.date_to) || undefined} />
            </div>
          </div>
        )}
        <div className="flex flex-col gap-2">
          <Label htmlFor="rep-warehouse">Raktár</Label>
          <Select value={warehouse} onValueChange={setWarehouse}>
            <SelectTrigger id="rep-warehouse" className="w-52">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value={ALL}>Minden raktár</SelectItem>
              {warehouses.data?.data.map((w) => (
                <SelectItem key={w.id} value={String(w.id)}>
                  {w.name}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </div>
        {exportQuery && (
          <Button asChild variant="outline" className="lg:ml-auto">
            <a href={`/api/v1/reports/sales/export?${exportQuery}`} download>
              <Download /> Értékesítés CSV
            </a>
          </Button>
        )}
      </div>

      {sales.error ? (
        <p role="alert" className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">
          {rangeError(sales.error)}
        </p>
      ) : null}

      <section className="flex flex-col gap-4" aria-labelledby="sales-heading">
        <div className="flex items-baseline justify-between gap-3">
          <h2 id="sales-heading" className="text-lg font-semibold">
            Értékesítés
          </h2>
          {s && (
            <p className="text-sm text-muted-foreground">
              {formatDay(s.period.date_from, "long")} – {formatDay(s.period.date_to, "long")} ({s.period.days} nap)
            </p>
          )}
        </div>

        <div className={cn("grid gap-4 md:grid-cols-2 xl:grid-cols-4", sales.loading && s && "opacity-60")}>
          {(
            [
              ["Bevétel", "revenue", (v: SalesReport["totals"]) => formatHuf(v.revenue)],
              ["Teljesített rendelések", "orders", (v: SalesReport["totals"]) => String(v.orders)],
              ["Eladott mennyiség", "units", (v: SalesReport["totals"]) => formatQty(v.units)],
              ["Átlagos rendelésérték", "average_order", (v: SalesReport["totals"]) => formatHuf(v.average_order)],
            ] as const
          ).map(([label, key, fmt]) => (
            <Card key={key} className="gap-2">
              <CardHeader>
                <CardTitle className="text-sm font-medium text-muted-foreground">{label}</CardTitle>
              </CardHeader>
              <CardContent>
                {s ? (
                  <>
                    <div className="text-2xl font-semibold tracking-tight tabular-nums">{fmt(s.totals)}</div>
                    <div className="mt-1 text-xs text-muted-foreground">
                      <Change value={s.change[key]} suffix={`(előző időszak: ${fmt(s.previous)})`} />
                    </div>
                  </>
                ) : (
                  <Skeleton className="h-8 w-32" />
                )}
              </CardContent>
            </Card>
          ))}
        </div>

        <Card>
          <CardHeader>
            <CardTitle>{s?.period.bucket === "month" ? "Havi bevétel" : "Napi bevétel"}</CardTitle>
            <CardDescription>Teljesített rendelések a teljesítés napja szerint</CardDescription>
            <CardAction>
              <Button variant="ghost" size="sm" onClick={() => setShowTable((v) => !v)} aria-expanded={showTable}>
                {showTable ? "Diagram" : "Táblázat"}
              </Button>
            </CardAction>
          </CardHeader>
          <CardContent>
            {!s ? (
              <Skeleton className="h-[300px]" />
            ) : showTable ? (
              <div className="max-h-[300px] overflow-y-auto rounded-lg border">
                <Table>
                  <TableHeader>
                    <TableRow className="hover:bg-transparent">
                      <TableHead>{s.period.bucket === "month" ? "Hónap" : "Nap"}</TableHead>
                      <TableHead className="text-right">Rendelések</TableHead>
                      <TableHead className="text-right">Bevétel</TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {s.series.map((p) => (
                      <TableRow key={p.date}>
                        <TableCell>{formatDay(p.date, s.period.bucket === "month" ? "month" : "long")}</TableCell>
                        <TableCell className="text-right tabular-nums">{p.orders}</TableCell>
                        <TableCell className="text-right tabular-nums">{formatHuf(p.revenue)}</TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              </div>
            ) : (
              <RevenueChart data={s.series} bucket={s.period.bucket} height={300} />
            )}
          </CardContent>
        </Card>

        <div className="grid gap-4 lg:grid-cols-3">
          <ListCard title="Legtöbb bevételt hozó termékek" description="Top 10, bevétel szerint">
            {s && (
              <RankedBars
                rows={s.top_products.map((p) => ({
                  key: p.id,
                  label: p.name,
                  sublabel: `${p.sku} · ${p.quantity} db`,
                  value: Number(p.revenue),
                  display: formatHuf(p.revenue),
                }))}
              />
            )}
          </ListCard>
          <ListCard title="Legnagyobb vevők" description="Top 10, bevétel szerint">
            {s && (
              <RankedBars
                rows={s.top_customers.map((c) => ({
                  key: c.id,
                  label: c.name,
                  sublabel: `${c.orders} rendelés`,
                  value: Number(c.revenue),
                  display: formatHuf(c.revenue),
                }))}
              />
            )}
          </ListCard>
          <ListCard title="Bevétel kategóriánként" description="Minden eladott tétel">
            {s && (
              <RankedBars
                rows={s.by_category.map((c) => ({
                  key: c.name,
                  label: c.name,
                  sublabel: `${c.quantity} db`,
                  value: Number(c.revenue),
                  display: formatHuf(c.revenue),
                }))}
              />
            )}
          </ListCard>
        </div>
      </section>

      <section className="flex flex-col gap-4" aria-labelledby="stock-heading">
        <div className="flex items-baseline justify-between gap-3">
          <h2 id="stock-heading" className="text-lg font-semibold">
            Készlet
          </h2>
          {inv && (
            <p className="text-sm text-muted-foreground">
              Összesen {formatHuf(inv.totals.stock_value)} beszerzési áron · {formatQty(inv.totals.quantity_on_hand)}, ebből{" "}
              {formatQty(inv.totals.quantity_reserved)} foglalt
            </p>
          )}
        </div>
        <div className="grid gap-4 lg:grid-cols-2">
          <ListCard title="Készletérték raktáranként">
            {inv && (
              <RankedBars
                rows={inv.by_warehouse.map((w) => ({
                  key: w.id,
                  label: w.name,
                  sublabel: `${w.quantity_on_hand} db, ${w.quantity_reserved} foglalt`,
                  value: Number(w.stock_value),
                  display: formatHuf(w.stock_value),
                }))}
              />
            )}
          </ListCard>
          <ListCard title="Készletérték kategóriánként">
            {inv && (
              <RankedBars
                rows={inv.by_category.map((c) => ({
                  key: c.name,
                  label: c.name,
                  sublabel: `${c.quantity_on_hand} db`,
                  value: Number(c.stock_value),
                  display: formatHuf(c.stock_value),
                }))}
              />
            )}
          </ListCard>
        </div>

        <Card id="low-stock" className="scroll-mt-20">
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <TriangleAlert className="size-4 text-amber-500" /> Alacsony készletű termékek
            </CardTitle>
            <CardDescription>
              Aktív termékek, amelyek szabad készlete (minden raktárban együtt) a rendelési szinten vagy alatta van.
            </CardDescription>
            <CardAction>
              <Button asChild variant="outline" size="sm">
                <a href="/api/v1/reports/low-stock/export" download>
                  <Download /> CSV
                </a>
              </Button>
            </CardAction>
          </CardHeader>
          <CardContent>
            {!inv ? (
              <Skeleton className="h-48" />
            ) : inv.low_stock.length === 0 ? (
              <p className="py-6 text-center text-sm text-muted-foreground">Minden termékből van elég.</p>
            ) : (
              <div className="rounded-lg border">
                <Table>
                  <TableHeader>
                    <TableRow className="hover:bg-transparent">
                      <TableHead>Termék</TableHead>
                      <TableHead className="text-right">Készlet</TableHead>
                      <TableHead className="text-right">Foglalt</TableHead>
                      <TableHead className="text-right">Szabad</TableHead>
                      <TableHead className="text-right">Rendelési szint</TableHead>
                      <TableHead className="text-right">Hiány</TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {inv.low_stock.map((p) => (
                      <TableRow key={p.id}>
                        <TableCell>
                          <span className="block">{p.name}</span>
                          <span className="font-mono text-xs text-muted-foreground">{p.sku}</span>
                        </TableCell>
                        <TableCell className="text-right tabular-nums">{p.quantity_on_hand}</TableCell>
                        <TableCell className="text-right tabular-nums text-muted-foreground">{p.quantity_reserved || "—"}</TableCell>
                        <TableCell
                          className={cn(
                            "text-right font-medium tabular-nums",
                            p.quantity_available <= 0 ? "text-destructive" : "text-amber-600 dark:text-amber-400",
                          )}
                        >
                          {p.quantity_available <= 0 ? `${p.quantity_available} (elfogyott)` : p.quantity_available}
                        </TableCell>
                        <TableCell className="text-right tabular-nums">{p.reorder_level}</TableCell>
                        <TableCell className="text-right tabular-nums">
                          {Math.max(p.reorder_level - p.quantity_available, 0) || "—"}
                        </TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              </div>
            )}
          </CardContent>
        </Card>
      </section>
    </div>
  );
}

function rangeError(err: unknown): string {
  const details = err instanceof ApiError ? err.details : undefined;
  if (details?.date_to === "before_start") return "A kezdő dátum nem lehet a záró dátum után.";
  if (details?.date_from === "range_too_long") return "Legfeljebb 366 napos időszak kérdezhető le.";
  if (details?.date_from || details?.date_to) return "Adj meg érvényes kezdő és záró dátumot.";
  return errorMessage(err, "A kimutatás betöltése nem sikerült.");
}

function ListCard({ title, description, children }: { title: string; description?: string; children: React.ReactNode }) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>{title}</CardTitle>
        {description && <CardDescription>{description}</CardDescription>}
      </CardHeader>
      <CardContent>{children ?? <Skeleton className="h-48" />}</CardContent>
    </Card>
  );
}
