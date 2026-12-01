"use client";

import { ArrowLeftRight, PackagePlus, PackageSearch, Search, Warehouse as WarehouseIcon } from "lucide-react";
import { useState } from "react";

import { nextSort, SortableHead, type SortState } from "@/components/data-table/sortable-head";
import { TablePagination } from "@/components/data-table/table-pagination";
import { EmptyRow, ErrorRow, SkeletonRows } from "@/components/data-table/table-states";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useApi, useDebounced } from "@/hooks/use-api";
import { errorMessage } from "@/lib/api/errors";
import { useAuth } from "@/lib/auth";
import { formatHuf } from "@/lib/format";
import { cn } from "@/lib/utils";
import type { Paginated, Warehouse, WarehouseStockRow } from "@/types/api";

import { StockOperationDialog, type StockOperation } from "./stock-operation-dialog";

type SortKey = "sku" | "name" | "quantity_on_hand" | "quantity_available";
const PER_PAGE = 50;
const COLS = 5;

export function WarehousesPage() {
  const { user } = useAuth();
  const canWrite = user?.role === "admin" || user?.role === "staff";
  const [version, setVersion] = useState(0);
  const warehouses = useApi<{ data: Warehouse[] }>(`/warehouses?v=${version}`);
  const [selected, setSelected] = useState<number | null>(null);
  const [operation, setOperation] = useState<StockOperation | null>(null);

  const list = warehouses.data?.data ?? [];
  const current = list.find((w) => w.id === selected) ?? list[0];

  return (
    <div className="flex flex-col gap-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p className="text-sm text-muted-foreground">
          Raktáronkénti fizikai, foglalt és szabad készlet. A foglalt mennyiség visszaigazolt rendelésekhez tartozik.
        </p>
        {canWrite && (
          <div className="flex gap-2">
            <Button variant="outline" onClick={() => setOperation("transfer")}>
              <ArrowLeftRight /> Áthelyezés
            </Button>
            <Button onClick={() => setOperation("receipt")}>
              <PackagePlus /> Bevételezés
            </Button>
          </div>
        )}
      </div>

      <div className="grid gap-4 md:grid-cols-3" role="tablist" aria-label="Raktárak">
        {warehouses.loading && !warehouses.data
          ? Array.from({ length: 3 }).map((_, i) => <Skeleton key={i} className="h-36" />)
          : list.map((w) => {
              const active = current?.id === w.id;
              return (
                <button
                  key={w.id}
                  type="button"
                  role="tab"
                  aria-selected={active}
                  onClick={() => setSelected(w.id)}
                  className={cn(
                    "flex flex-col gap-3 rounded-xl border bg-card p-5 text-left shadow-sm transition-colors outline-none hover:border-primary/40 focus-visible:ring-[3px] focus-visible:ring-ring/50",
                    active && "border-primary ring-1 ring-primary",
                  )}
                >
                  <div className="flex items-center justify-between">
                    <div className="flex items-center gap-2">
                      <WarehouseIcon className="size-4 text-muted-foreground" />
                      <span className="font-semibold">{w.name}</span>
                    </div>
                    <Badge variant="outline" className="font-mono">
                      {w.code}
                    </Badge>
                  </div>
                  <dl className="grid grid-cols-3 gap-2 text-sm">
                    <div>
                      <dt className="text-xs text-muted-foreground">Termék</dt>
                      <dd className="font-medium tabular-nums">{w.product_count}</dd>
                    </div>
                    <div>
                      <dt className="text-xs text-muted-foreground">Készlet / foglalt</dt>
                      <dd className="font-medium tabular-nums">
                        {w.quantity_on_hand} / {w.quantity_reserved}
                      </dd>
                    </div>
                    <div>
                      <dt className="text-xs text-muted-foreground">Készletérték</dt>
                      <dd className="font-medium tabular-nums">{formatHuf(w.stock_value)}</dd>
                    </div>
                  </dl>
                </button>
              );
            })}
      </div>
      {warehouses.error != null && !warehouses.data && (
        <p className="text-sm text-destructive">{errorMessage(warehouses.error, "A raktárak betöltése nem sikerült.")}</p>
      )}

      {current && <WarehouseStock key={current.id} warehouse={current} version={version} />}

      <StockOperationDialog
        operation={operation}
        warehouses={list}
        defaultWarehouseId={current?.id}
        onOpenChange={(open) => !open && setOperation(null)}
        onDone={() => {
          setOperation(null);
          setVersion((v) => v + 1);
        }}
      />
    </div>
  );
}

function WarehouseStock({ warehouse, version }: { warehouse: Warehouse; version: number }) {
  const [query, setQuery] = useState("");
  const [inStockOnly, setInStockOnly] = useState(true);
  const [sort, setSort] = useState<SortState<SortKey>>({ key: "sku", order: "asc" });
  const [page, setPage] = useState(1);
  const q = useDebounced(query.trim());

  const params = new URLSearchParams({
    page: String(page),
    per_page: String(PER_PAGE),
    sort: sort.key,
    order: sort.order,
    in_stock_only: inStockOnly ? "1" : "0",
    v: String(version),
  });
  if (q) params.set("q", q);
  const stock = useApi<Paginated<WarehouseStockRow>>(`/warehouses/${warehouse.id}/stock?${params}`);
  const onSort = (key: SortKey) => {
    setSort((s) => nextSort(s, key));
    setPage(1);
  };

  return (
    <section className="flex flex-col gap-3" aria-label={`${warehouse.name} készlete`}>
      <div className="flex flex-wrap items-center gap-3">
        <h2 className="text-base font-semibold">{warehouse.name} készlete</h2>
        <div className="relative ml-auto w-full sm:w-72">
          <Search className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-muted-foreground" />
          <Input
            type="search"
            value={query}
            onChange={(e) => {
              setQuery(e.target.value);
              setPage(1);
            }}
            placeholder="Keresés a raktárban…"
            aria-label="Keresés a raktár készletében"
            className="pl-8"
          />
        </div>
        <Label className="flex items-center gap-2 text-sm font-normal">
          <input
            type="checkbox"
            className="size-4 accent-primary"
            checked={inStockOnly}
            onChange={(e) => {
              setInStockOnly(e.target.checked);
              setPage(1);
            }}
          />
          Csak készleten lévők
        </Label>
      </div>

      <Card className="gap-0 py-0">
        <Table>
          <TableHeader>
            <TableRow className="hover:bg-transparent">
              <SortableHead label="Cikkszám" sortKey="sku" sort={sort} onSort={onSort} />
              <SortableHead label="Termék" sortKey="name" sort={sort} onSort={onSort} />
              <SortableHead label="Fizikai" sortKey="quantity_on_hand" sort={sort} onSort={onSort} align="right" />
              <TableHead className="text-right">Foglalt</TableHead>
              <SortableHead label="Szabad" sortKey="quantity_available" sort={sort} onSort={onSort} align="right" />
            </TableRow>
          </TableHeader>
          <TableBody>
            {stock.loading && !stock.data ? (
              <SkeletonRows cols={COLS} rows={6} />
            ) : stock.error && !stock.data ? (
              <ErrorRow cols={COLS} message={errorMessage(stock.error, "A készlet betöltése nem sikerült.")} onRetry={stock.reload} />
            ) : stock.data?.data.length === 0 ? (
              <EmptyRow
                cols={COLS}
                icon={PackageSearch}
                title="Nincs megjeleníthető készlet"
                hint={inStockOnly ? "Ebben a raktárban nincs a szűrésnek megfelelő készleten lévő termék." : "Nincs találat."}
              />
            ) : (
              stock.data?.data.map((r) => (
                <TableRow key={r.product_id} className={cn(stock.loading && "opacity-60")}>
                  <TableCell className="font-mono text-xs">{r.sku}</TableCell>
                  <TableCell className="max-w-80 truncate">{r.name}</TableCell>
                  <TableCell className="text-right tabular-nums">{r.quantity_on_hand}</TableCell>
                  <TableCell className="text-right text-muted-foreground tabular-nums">{r.quantity_reserved || "—"}</TableCell>
                  <TableCell className="text-right font-medium tabular-nums">{r.quantity_available}</TableCell>
                </TableRow>
              ))
            )}
          </TableBody>
        </Table>
        <TablePagination page={page} perPage={PER_PAGE} total={stock.data?.meta.total ?? 0} noun="termék" onPage={setPage} />
      </Card>
    </section>
  );
}
