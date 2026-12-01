"use client";

import { ArrowDownRight, ArrowRight, ArrowUpRight, ClipboardList, Package, TriangleAlert, Wallet, type LucideIcon } from "lucide-react";
import Link from "next/link";
import { useState } from "react";

import { RevenueChart } from "@/components/charts/revenue-chart";
import { OrderStatusBadge } from "@/components/orders/order-status-badge";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { useApi } from "@/hooks/use-api";
import { errorMessage } from "@/lib/api/errors";
import { formatDateTime, formatDay, formatHuf } from "@/lib/format";
import { cn } from "@/lib/utils";
import type { Dashboard } from "@/types/api";

import { SystemStatus } from "./system-status";

const PERIODS = [7, 30, 90] as const;

export function DashboardView() {
  const [days, setDays] = useState<(typeof PERIODS)[number]>(30);
  const dash = useApi<{ data: Dashboard }>(`/dashboard?days=${days}`);
  const d = dash.data?.data;

  if (dash.error && !d) {
    return (
      <Card>
        <CardContent className="flex flex-col items-center gap-3 py-10 text-center">
          <p className="text-sm text-destructive">{errorMessage(dash.error, "A dashboard betöltése nem sikerült.")}</p>
          <Button variant="outline" size="sm" onClick={dash.reload}>
            Újrapróbálás
          </Button>
        </CardContent>
      </Card>
    );
  }

  const k = d?.kpis;
  return (
    <div className="flex flex-col gap-6">
      <div className="grid gap-4 md:grid-cols-2 xl:grid-cols-4">
        <Kpi
          label={`Bevétel, utolsó ${days} nap`}
          icon={Wallet}
          value={k && formatHuf(k.revenue)}
          hint={k && <Change value={k.revenue_change} suffix={`előző ${days} naphoz képest`} />}
        />
        <Kpi
          label="Készletérték"
          icon={Package}
          value={k && formatHuf(k.stock_value)}
          hint={k && `${k.active_products} aktív termék, beszerzési áron`}
        />
        <Kpi
          label="Nyitott rendelések"
          icon={ClipboardList}
          value={k && String(k.open_orders.count)}
          hint={
            k &&
            `${formatHuf(k.open_orders.value)} · ${k.open_orders.draft} piszkozat, ${k.open_orders.confirmed + k.open_orders.fulfilling} foglalt`
          }
          href="/orders"
        />
        <Kpi
          label="Alacsony készlet"
          icon={TriangleAlert}
          value={k && String(k.low_stock_count)}
          hint="termék a rendelési szint alatt"
          tone={k && k.low_stock_count > 0 ? "warning" : undefined}
          href="/reports#low-stock"
        />
      </div>

      <div className="grid gap-4 xl:grid-cols-3">
        <Card className="xl:col-span-2">
          <CardHeader>
            <CardTitle>Napi bevétel</CardTitle>
            <CardDescription>
              {d ? `${formatDay(d.period.date_from, "long")} – ${formatDay(d.period.date_to, "long")}, teljesített rendelések` : " "}
            </CardDescription>
            <CardAction>
              <div className="flex rounded-md border p-0.5" role="group" aria-label="Időszak">
                {PERIODS.map((p) => (
                  <button
                    key={p}
                    type="button"
                    aria-pressed={days === p}
                    onClick={() => setDays(p)}
                    className={cn(
                      "rounded px-2.5 py-1 text-xs font-medium transition-colors",
                      days === p ? "bg-primary text-primary-foreground" : "text-muted-foreground hover:text-foreground",
                    )}
                  >
                    {p} nap
                  </button>
                ))}
              </div>
            </CardAction>
          </CardHeader>
          <CardContent className={cn(dash.loading && d && "opacity-60")}>
            {d ? <RevenueChart data={d.sales} /> : <Skeleton className="h-[280px]" />}
          </CardContent>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle>Alacsony készlet</CardTitle>
            <CardDescription>Szabad készlet a rendelési szinten vagy alatta</CardDescription>
            <CardAction>
              <Button asChild variant="ghost" size="sm">
                <Link href="/reports#low-stock">
                  Mind <ArrowRight />
                </Link>
              </Button>
            </CardAction>
          </CardHeader>
          <CardContent>
            {!d ? (
              <Skeleton className="h-48" />
            ) : d.low_stock.length === 0 ? (
              <p className="py-6 text-center text-sm text-muted-foreground">Minden termékből van elég.</p>
            ) : (
              <ul className="flex flex-col divide-y">
                {d.low_stock.map((p) => (
                  <li key={p.id} className="flex items-center justify-between gap-3 py-2 text-sm">
                    <span className="min-w-0">
                      <span className="block truncate">{p.name}</span>
                      <span className="font-mono text-xs text-muted-foreground">{p.sku}</span>
                    </span>
                    <span className="shrink-0 text-right">
                      <span
                        className={cn(
                          "block font-medium tabular-nums",
                          p.quantity_available <= 0 ? "text-destructive" : "text-amber-600 dark:text-amber-400",
                        )}
                      >
                        {p.quantity_available <= 0 ? "Elfogyott" : `${p.quantity_available} ${p.unit}`}
                      </span>
                      <span className="text-xs text-muted-foreground">min. {p.reorder_level}</span>
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </CardContent>
        </Card>
      </div>

      <div className="grid gap-4 xl:grid-cols-3">
        <Card className="xl:col-span-2">
          <CardHeader>
            <CardTitle>Legutóbbi rendelések</CardTitle>
            <CardAction>
              <Button asChild variant="ghost" size="sm">
                <Link href="/orders">
                  Összes <ArrowRight />
                </Link>
              </Button>
            </CardAction>
          </CardHeader>
          <CardContent>
            {!d ? (
              <Skeleton className="h-48" />
            ) : (
              <ul className="flex flex-col divide-y">
                {d.recent_orders.map((o) => (
                  <li key={o.id} className="flex items-center justify-between gap-3 py-2.5 text-sm">
                    <span className="min-w-0">
                      <span className="font-mono text-xs">{o.order_number}</span>
                      <span className="block truncate">{o.customer_name}</span>
                    </span>
                    <span className="flex shrink-0 items-center gap-3">
                      <span className="hidden text-xs text-muted-foreground sm:inline">
                        {formatDateTime(o.created_at)} · {o.warehouse_code}
                      </span>
                      <span className="w-28 text-right font-medium tabular-nums">{formatHuf(o.total_amount)}</span>
                      <span className="w-28 text-right">
                        <OrderStatusBadge status={o.status} />
                      </span>
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </CardContent>
        </Card>
        <SystemStatus />
      </div>
    </div>
  );
}

function Kpi({
  label,
  icon: Icon,
  value,
  hint,
  tone,
  href,
}: {
  label: string;
  icon: LucideIcon;
  value: string | undefined;
  hint: React.ReactNode;
  tone?: "warning";
  href?: string;
}) {
  const body = (
    <Card className={cn("h-full gap-3", href && "transition-colors hover:bg-accent/40")}>
      <CardHeader className="flex flex-row items-center justify-between">
        <CardTitle className="text-sm font-medium text-muted-foreground">{label}</CardTitle>
        <Icon className={cn("size-4 text-muted-foreground", tone === "warning" && "text-amber-500")} />
      </CardHeader>
      <CardContent>
        {value === undefined ? (
          <Skeleton className="h-8 w-32" />
        ) : (
          <div className="text-2xl font-semibold tracking-tight tabular-nums">{value}</div>
        )}
        <div className="mt-1 text-xs text-muted-foreground">{hint}</div>
      </CardContent>
    </Card>
  );
  return href ? (
    <Link href={href} className="rounded-xl outline-none focus-visible:ring-[3px] focus-visible:ring-ring/50">
      {body}
    </Link>
  ) : (
    body
  );
}

/** Változás az előző időszakhoz képest: nyíl + előjel + szöveg, soha nem csak szín (akadálymentesség). */
export function Change({ value, suffix }: { value: number | null; suffix: string }) {
  if (value === null) return <span>Az előző időszakban nem volt forgalom</span>;
  const up = value >= 0;
  const Icon = up ? ArrowUpRight : ArrowDownRight;
  return (
    <span className="inline-flex items-center gap-1">
      <span className={cn("inline-flex items-center font-medium", up ? "text-emerald-600 dark:text-emerald-400" : "text-destructive")}>
        <Icon className="size-3.5" />
        {up ? "+" : "−"}
        {Math.abs(value).toLocaleString("hu-HU")}%
      </span>
      {suffix}
    </span>
  );
}
