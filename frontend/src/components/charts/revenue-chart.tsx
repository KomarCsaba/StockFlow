"use client";

import {
  Bar,
  BarChart,
  CartesianGrid,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";

import { formatDay, formatHuf, formatHufCompact } from "@/lib/format";
import type { SalesPoint } from "@/types/api";

interface Props {
  data: SalesPoint[];
  bucket?: "day" | "month";
  height?: number;
}

/**
 * Napi vagy havi árbevétel: egyetlen adatsor, ezért egy szín (--chart-1) és
 * nincs jelmagyarázat; a kártya címe nevezi meg. Hoverre a pontos összeg és a
 * rendelések száma látszik.
 */
export function RevenueChart({ data, bucket = "day", height = 280 }: Props) {
  const points = data.map((p) => ({ ...p, value: Number(p.revenue) }));
  const tickEvery =
    bucket === "month" ? 0 : Math.max(0, Math.ceil(points.length / 8) - 1);

  return (
    <div style={{ height }} className="w-full">
      <ResponsiveContainer width="100%" height="100%">
        <BarChart
          data={points}
          margin={{ top: 8, right: 8, bottom: 0, left: 0 }}
          barCategoryGap={2}
        >
          <CartesianGrid vertical={false} stroke="var(--border)" />
          <XAxis
            dataKey="date"
            tickLine={false}
            axisLine={false}
            interval={tickEvery}
            tickMargin={8}
            tick={{ fill: "var(--muted-foreground)", fontSize: 12 }}
            tickFormatter={(d: string) =>
              bucket === "month"
                ? d.endsWith("-01-01") || d === points[0]?.date
                  ? `${d.slice(0, 4)}. ${formatDay(d, "month-short")}`
                  : formatDay(d, "month-short")
                : formatDay(d)
            }
          />
          <YAxis
            width={72}
            tickLine={false}
            axisLine={false}
            tick={{ fill: "var(--muted-foreground)", fontSize: 12 }}
            tickFormatter={(v: number) => formatHufCompact(v)}
          />
          <Tooltip
            cursor={{ fill: "var(--muted)" }}
            content={({ active, payload }) => (
              <RevenueTooltip
                active={active}
                point={payload?.[0]?.payload as RevenuePoint | undefined}
                bucket={bucket}
              />
            )}
          />
          <Bar
            dataKey="value"
            name="Bevétel"
            fill="var(--chart-1)"
            radius={[4, 4, 0, 0]}
            maxBarSize={36}
            isAnimationActive={false}
          />
        </BarChart>
      </ResponsiveContainer>
    </div>
  );
}

type RevenuePoint = SalesPoint & { value: number };

function RevenueTooltip({
  active,
  point: p,
  bucket,
}: {
  active?: boolean;
  point?: RevenuePoint;
  bucket: "day" | "month";
}) {
  if (!active || !p) return null;
  return (
    <div className="rounded-md border bg-popover px-3 py-2 text-sm shadow-md">
      <p className="text-xs text-muted-foreground">
        {formatDay(p.date, bucket === "month" ? "month" : "long")}
      </p>
      <p className="font-semibold tabular-nums">{formatHuf(p.revenue)}</p>
      <p className="text-xs text-muted-foreground">
        {p.orders} teljesített rendelés
      </p>
    </div>
  );
}
