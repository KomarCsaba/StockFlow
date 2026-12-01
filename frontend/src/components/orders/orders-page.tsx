"use client";

import { Plus, Search, ShoppingCart, X } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { ConfirmDialog, type ConfirmOptions } from "@/components/data-table/confirm-dialog";
import { nextSort, SortableHead, type SortState } from "@/components/data-table/sortable-head";
import { TablePagination } from "@/components/data-table/table-pagination";
import { EmptyRow, ErrorRow, SkeletonRows } from "@/components/data-table/table-states";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useApi, useDebounced } from "@/hooks/use-api";
import { api, ApiError } from "@/lib/api/client";
import { errorMessage } from "@/lib/api/errors";
import { useAuth } from "@/lib/auth";
import { formatDateTime, formatHuf } from "@/lib/format";
import { cn } from "@/lib/utils";
import type { OrderAction, OrderDetail, OrderList, OrderStatus, Warehouse } from "@/types/api";

import { OrderDetailSheet } from "./order-detail-sheet";
import { OrderFormDialog } from "./order-form-dialog";
import { insufficientStockMessage } from "./order-messages";
import { ORDER_STATUS_LABELS, OrderStatusBadge } from "./order-status-badge";

type SortKey = "order_number" | "customer" | "total_amount" | "created_at";
type Tab = "all" | "open" | OrderStatus;
const TABS: Tab[] = ["all", "open", "draft", "confirmed", "fulfilling", "fulfilled", "cancelled"];
const ALL = "all";
const PER_PAGE = 20;
const COLS = 6;

export function OrdersPage() {
  const { user } = useAuth();
  const canWrite = user?.role === "admin" || user?.role === "staff";

  const [query, setQuery] = useState("");
  const [tab, setTab] = useState<Tab>("all");
  const [warehouse, setWarehouse] = useState(ALL);
  const [sort, setSort] = useState<SortState<SortKey>>({ key: "created_at", order: "desc" });
  const [page, setPage] = useState(1);
  const [version, setVersion] = useState(0);

  const [detailId, setDetailId] = useState<number | null>(null);
  const [editing, setEditing] = useState<OrderDetail | null>(null);
  const [formOpen, setFormOpen] = useState(false);
  const [confirm, setConfirm] = useState<ConfirmOptions | null>(null);
  const [busy, setBusy] = useState(false);

  const debouncedQuery = useDebounced(query.trim());
  const params = new URLSearchParams({
    page: String(page),
    per_page: String(PER_PAGE),
    sort: sort.key,
    order: sort.order,
    v: String(version),
  });
  if (debouncedQuery) params.set("q", debouncedQuery);
  if (tab !== "all") params.set("status", tab);
  if (warehouse !== ALL) params.set("warehouse_id", warehouse);

  const list = useApi<OrderList>(`/orders?${params}`);
  const warehouses = useApi<{ data: Warehouse[] }>("/warehouses");
  const counts = list.data?.meta.status_counts;
  const total = list.data?.meta.total ?? 0;
  const filtered = Boolean(debouncedQuery) || tab !== "all" || warehouse !== ALL;
  const refresh = () => setVersion((v) => v + 1);
  const onSort = (key: SortKey) => {
    setSort((s) => nextSort(s, key));
    setPage(1);
  };

  const tabCount = (t: Tab) =>
    !counts
      ? null
      : t === "all"
        ? Object.values(counts).reduce((a, b) => a + b, 0)
        : t === "open"
          ? counts.draft + counts.confirmed + counts.fulfilling
          : counts[t];

  async function run(action: () => Promise<unknown>, success: string) {
    setBusy(true);
    try {
      await action();
      toast.success(success);
    } catch (err) {
      toast.error(
        err instanceof ApiError && err.code === "insufficient_stock"
          ? insufficientStockMessage(err, "a rendelés raktárában")
          : errorMessage(err),
      );
    } finally {
      setBusy(false);
      refresh();
    }
  }

  function onAction(action: OrderAction, o: OrderDetail) {
    const post = (path: string) => () => api.post(`/orders/${o.id}/${path}`);
    switch (action) {
      case "update":
        setEditing(o);
        setFormOpen(true);
        return;
      case "confirm":
        run(post("confirm"), `${o.order_number} visszaigazolva, a készlet lefoglalva.`);
        return;
      case "start":
        run(post("start"), `${o.order_number}: komissiózás elindítva.`);
        return;
      case "fulfil":
        setConfirm({
          title: `${o.order_number} teljesítése`,
          description: `A lefoglalt ${o.items.reduce((s, i) => s + i.quantity, 0)} db termék kikerül a(z) ${o.warehouse_name} készletéből, és kiadásként bekerül a készletnaplóba. Ez nem vonható vissza.`,
          action: "Teljesítés",
          onConfirm: () => run(post("fulfil"), `${o.order_number} teljesítve.`),
        });
        return;
      case "cancel":
        setConfirm({
          title: `${o.order_number} visszavonása`,
          description:
            o.status === "draft"
              ? "A piszkozat visszavont állapotba kerül. Készletet nem érint."
              : "A rendelés foglalásai felszabadulnak, a termékek újra szabad készletként jelennek meg. Ez nem vonható vissza.",
          action: "Visszavonás",
          destructive: true,
          onConfirm: () => run(post("cancel"), `${o.order_number} visszavonva.`),
        });
        return;
      case "delete":
        setConfirm({
          title: "Piszkozat törlése",
          description: `${o.order_number} véglegesen törlődik. A piszkozat még nem érintett készletet.`,
          action: "Törlés",
          destructive: true,
          onConfirm: () =>
            run(async () => {
              await api.delete(`/orders/${o.id}`);
              setDetailId(null);
            }, "Piszkozat törölve."),
        });
        return;
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap gap-1 border-b" role="tablist" aria-label="Rendelés állapota">
        {TABS.map((t) => {
          const n = tabCount(t);
          return (
            <button
              key={t}
              role="tab"
              aria-selected={tab === t}
              onClick={() => {
                setTab(t);
                setPage(1);
              }}
              className={cn(
                "-mb-px flex items-center gap-1.5 border-b-2 px-3 py-2 text-sm transition-colors",
                tab === t
                  ? "border-primary font-medium text-foreground"
                  : "border-transparent text-muted-foreground hover:text-foreground",
              )}
            >
              {t === "all" ? "Összes" : t === "open" ? "Nyitott" : ORDER_STATUS_LABELS[t]}
              {n !== null && <span className="rounded-full bg-muted px-1.5 text-xs tabular-nums">{n}</span>}
            </button>
          );
        })}
      </div>

      <div className="flex flex-col gap-3 lg:flex-row lg:items-center">
        <div className="relative flex-1 lg:max-w-sm">
          <Search className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-muted-foreground" />
          <Input
            type="search"
            value={query}
            onChange={(e) => {
              setQuery(e.target.value);
              setPage(1);
            }}
            placeholder="Rendelésszám vagy vevő…"
            aria-label="Rendelések keresése"
            className="pl-8"
          />
        </div>
        <div className="flex flex-wrap gap-2">
          <Select
            value={warehouse}
            onValueChange={(v) => {
              setWarehouse(v);
              setPage(1);
            }}
          >
            <SelectTrigger aria-label="Raktár" className="w-52">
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
          {filtered && (
            <Button
              variant="ghost"
              onClick={() => {
                setQuery("");
                setTab("all");
                setWarehouse(ALL);
                setPage(1);
              }}
            >
              <X /> Szűrők törlése
            </Button>
          )}
        </div>
        {canWrite && (
          <Button
            className="lg:ml-auto"
            onClick={() => {
              setEditing(null);
              setFormOpen(true);
            }}
          >
            <Plus /> Új rendelés
          </Button>
        )}
      </div>

      <Card className="gap-0 py-0">
        <Table>
          <TableHeader>
            <TableRow className="hover:bg-transparent">
              <SortableHead label="Rendelés" sortKey="order_number" sort={sort} onSort={onSort} />
              <SortableHead label="Vevő" sortKey="customer" sort={sort} onSort={onSort} />
              <TableHead className="hidden md:table-cell">Raktár</TableHead>
              <TableHead>Állapot</TableHead>
              <SortableHead label="Összeg" sortKey="total_amount" sort={sort} onSort={onSort} align="right" />
              <SortableHead label="Létrehozva" sortKey="created_at" sort={sort} onSort={onSort} align="right" className="hidden sm:table-cell" />
            </TableRow>
          </TableHeader>
          <TableBody>
            {list.loading && !list.data ? (
              <SkeletonRows cols={COLS} />
            ) : list.error && !list.data ? (
              <ErrorRow cols={COLS} message={errorMessage(list.error, "A rendelések betöltése nem sikerült.")} onRetry={list.reload} />
            ) : list.data?.data.length === 0 ? (
              <EmptyRow
                cols={COLS}
                icon={ShoppingCart}
                title={filtered ? "Nincs találat" : "Még nincs rendelés"}
                hint={filtered ? "Próbálj más keresőszót vagy állapotot." : "Rögzítsd az első vevői rendelést."}
              />
            ) : (
              list.data?.data.map((o) => (
                <TableRow
                  key={o.id}
                  className={cn("cursor-pointer", list.loading && "opacity-60")}
                  onClick={() => setDetailId(o.id)}
                >
                  <TableCell>
                    <button
                      type="button"
                      className="font-mono text-sm font-medium outline-none hover:underline focus-visible:underline"
                      onClick={(e) => {
                        e.stopPropagation();
                        setDetailId(o.id);
                      }}
                    >
                      {o.order_number}
                    </button>
                    <span className="block text-xs text-muted-foreground">{o.item_count} tétel</span>
                  </TableCell>
                  <TableCell className="max-w-64 truncate">{o.customer_name}</TableCell>
                  <TableCell className="hidden font-mono text-xs md:table-cell">{o.warehouse_code}</TableCell>
                  <TableCell>
                    <OrderStatusBadge status={o.status} />
                  </TableCell>
                  <TableCell className="text-right font-medium tabular-nums">{formatHuf(o.total_amount)}</TableCell>
                  <TableCell className="hidden text-right text-sm text-muted-foreground sm:table-cell">
                    {formatDateTime(o.created_at)}
                  </TableCell>
                </TableRow>
              ))
            )}
          </TableBody>
        </Table>
        <TablePagination page={page} perPage={PER_PAGE} total={total} noun="rendelés" onPage={setPage} />
      </Card>

      <OrderDetailSheet
        orderId={detailId}
        onOpenChange={(open) => !open && setDetailId(null)}
        canWrite={canWrite}
        version={version}
        busy={busy}
        onAction={onAction}
      />

      <OrderFormDialog
        open={formOpen}
        order={editing}
        onOpenChange={setFormOpen}
        onSaved={(o) => {
          setFormOpen(false);
          refresh();
          setDetailId(o.id);
        }}
      />

      <ConfirmDialog options={confirm} onClose={() => setConfirm(null)} />
    </div>
  );
}
