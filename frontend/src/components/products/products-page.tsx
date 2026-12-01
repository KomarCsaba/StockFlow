"use client";

import {
  MoreHorizontal,
  PackageSearch,
  Plus,
  Search,
  X,
} from "lucide-react";
import { useSearchParams } from "next/navigation";
import { useState } from "react";
import { toast } from "sonner";

import { ConfirmDialog, type ConfirmOptions } from "@/components/data-table/confirm-dialog";
import { nextSort, SortableHead, type SortState } from "@/components/data-table/sortable-head";
import { TablePagination } from "@/components/data-table/table-pagination";
import { EmptyRow, ErrorRow, SkeletonRows } from "@/components/data-table/table-states";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import { Input } from "@/components/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useApi, useDebounced } from "@/hooks/use-api";
import { api } from "@/lib/api/client";
import { errorMessage } from "@/lib/api/errors";
import { useAuth } from "@/lib/auth";
import { formatHuf, formatQty } from "@/lib/format";
import { cn } from "@/lib/utils";
import type { Category, Paginated, Product, ProductDetail } from "@/types/api";

import { ProductDetailSheet } from "./product-detail-sheet";
import { ProductFormDialog } from "./product-form-dialog";
import { StockStatusBadge } from "./stock-status-badge";

type SortKey = "sku" | "name" | "sale_price" | "quantity_available";

const ALL = "all";
const PER_PAGE = 20;
const COLS = 6;

async function loadDetail(id: number) {
  return (await api.get<{ data: ProductDetail }>(`/products/${id}`)).data;
}

export function ProductsPage() {
  const { user } = useAuth();
  const canWrite = user?.role === "admin" || user?.role === "staff";
  const initialQuery = useSearchParams().get("q") ?? "";

  const [query, setQuery] = useState(initialQuery);
  const [category, setCategory] = useState(ALL);
  const [stockStatus, setStockStatus] = useState(ALL);
  const [status, setStatus] = useState("active");
  const [sort, setSort] = useState<SortState<SortKey>>({ key: "sku", order: "asc" });
  const [page, setPage] = useState(1);
  const [version, setVersion] = useState(0);

  const [detailId, setDetailId] = useState<number | null>(null);
  const [editing, setEditing] = useState<ProductDetail | null>(null);
  const [formOpen, setFormOpen] = useState(false);
  const [confirm, setConfirm] = useState<ConfirmOptions | null>(null);

  const debouncedQuery = useDebounced(query.trim());
  const params = new URLSearchParams({
    page: String(page),
    per_page: String(PER_PAGE),
    sort: sort.key,
    order: sort.order,
    status,
    v: String(version),
  });
  if (debouncedQuery) params.set("q", debouncedQuery);
  if (category !== ALL) params.set("category_id", category);
  if (stockStatus !== ALL) params.set("stock_status", stockStatus);

  const list = useApi<Paginated<Product>>(`/products?${params}`);
  const categories = useApi<{ data: Category[] }>("/categories");

  const total = list.data?.meta.total ?? 0;
  const filtered = Boolean(debouncedQuery) || category !== ALL || stockStatus !== ALL || status !== "active";

  const refresh = () => setVersion((v) => v + 1);
  const resetPage = <T,>(set: (v: T) => void) => (v: T) => {
    set(v);
    setPage(1);
  };

  function toggleSort(key: SortKey) {
    setSort((s) => nextSort(s, key));
    setPage(1);
  }

  async function openEdit(id: number) {
    try {
      setEditing(await loadDetail(id));
      setFormOpen(true);
    } catch (err) {
      toast.error(errorMessage(err));
    }
  }

  const askArchive = (p: Pick<Product, "id" | "sku">) =>
    setConfirm({
      title: "Termék archiválása",
      description: `A(z) ${p.sku} eltűnik az aktív listákból, de a korábbi mozgásai és rendelései megmaradnak. Bármikor visszaállítható.`,
      action: "Archiválás",
      onConfirm: () => run(() => api.post(`/products/${p.id}/archive`), `${p.sku} archiválva.`),
    });

  const askDelete = (p: ProductDetail) =>
    setConfirm({
      title: "Termék végleges törlése",
      description: `A(z) ${p.sku} még sosem szerepelt készletmozgásban vagy rendelésben, ezért véglegesen törölhető. Ez nem vonható vissza.`,
      action: "Törlés",
      destructive: true,
      onConfirm: () =>
        run(async () => {
          await api.delete(`/products/${p.id}`);
          setDetailId(null);
        }, `${p.sku} törölve.`),
    });

  async function run(action: () => Promise<unknown>, success: string) {
    try {
      await action();
      toast.success(success);
      refresh();
    } catch (err) {
      toast.error(errorMessage(err));
    }
  }

  const restore = (id: number) => run(() => api.post(`/products/${id}/unarchive`), "Termék visszaállítva.");

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-col gap-3 lg:flex-row lg:items-center">
        <div className="relative flex-1 lg:max-w-sm">
          <Search className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-muted-foreground" />
          <Input
            type="search"
            value={query}
            onChange={(e) => resetPage(setQuery)(e.target.value)}
            placeholder="Keresés cikkszámra vagy névre…"
            aria-label="Termékek keresése"
            className="pl-8"
          />
        </div>
        <div className="flex flex-wrap gap-2">
          <Select value={category} onValueChange={resetPage(setCategory)}>
            <SelectTrigger aria-label="Kategória" className="w-48">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value={ALL}>Minden kategória</SelectItem>
              {categories.data?.data.map((c) => (
                <SelectItem key={c.id} value={String(c.id)}>
                  {c.name}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          <Select value={stockStatus} onValueChange={resetPage(setStockStatus)}>
            <SelectTrigger aria-label="Készletállapot" className="w-40">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value={ALL}>Minden készlet</SelectItem>
              <SelectItem value="in_stock">Elérhető</SelectItem>
              <SelectItem value="low">Alacsony</SelectItem>
              <SelectItem value="out_of_stock">Elfogyott</SelectItem>
            </SelectContent>
          </Select>
          <Select value={status} onValueChange={resetPage(setStatus)}>
            <SelectTrigger aria-label="Állapot" className="w-36">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="active">Aktív</SelectItem>
              <SelectItem value="archived">Archivált</SelectItem>
              <SelectItem value="all">Összes</SelectItem>
            </SelectContent>
          </Select>
          {filtered && (
            <Button
              variant="ghost"
              onClick={() => {
                setQuery("");
                setCategory(ALL);
                setStockStatus(ALL);
                setStatus("active");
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
            <Plus /> Új termék
          </Button>
        )}
      </div>

      <Card className="gap-0 py-0">
        <Table>
          <TableHeader>
            <TableRow className="hover:bg-transparent">
              <SortableHead label="Cikkszám" sortKey="sku" sort={sort} onSort={toggleSort} />
              <SortableHead label="Termék" sortKey="name" sort={sort} onSort={toggleSort} />
              <SortableHead label="Eladási ár" sortKey="sale_price" sort={sort} onSort={toggleSort} align="right" />
              <SortableHead
                label="Elérhető készlet"
                sortKey="quantity_available"
                sort={sort}
                onSort={toggleSort}
                align="right"
              />
              <TableHead>Állapot</TableHead>
              <TableHead className="w-10">
                <span className="sr-only">Műveletek</span>
              </TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {list.loading && !list.data ? (
              <SkeletonRows cols={COLS} />
            ) : list.error && !list.data ? (
              <ErrorRow cols={COLS} message={errorMessage(list.error, "A termékek betöltése nem sikerült.")} onRetry={list.reload} />
            ) : list.data?.data.length === 0 ? (
              <EmptyRow
                cols={COLS}
                icon={PackageSearch}
                title={filtered ? "Nincs találat" : "Még nincs termék"}
                hint={filtered ? "Próbálj más keresőszót, vagy töröld a szűrőket." : "Hozd létre az első terméket az „Új termék” gombbal."}
              />
            ) : (
              list.data?.data.map((p) => (
                <TableRow
                  key={p.id}
                  className={cn("cursor-pointer", list.loading && "opacity-60", p.is_archived && "text-muted-foreground")}
                  onClick={() => setDetailId(p.id)}
                >
                  <TableCell className="font-mono text-xs">{p.sku}</TableCell>
                  <TableCell className="max-w-80">
                    <button
                      type="button"
                      className="block max-w-full truncate text-left font-medium outline-none hover:underline focus-visible:underline"
                      onClick={(e) => {
                        e.stopPropagation();
                        setDetailId(p.id);
                      }}
                    >
                      {p.name}
                    </button>
                    <span className="block text-xs text-muted-foreground">{p.category_name ?? "Nincs kategória"}</span>
                  </TableCell>
                  <TableCell className="text-right tabular-nums">{formatHuf(p.sale_price)}</TableCell>
                  <TableCell className="text-right tabular-nums">
                    {formatQty(p.quantity_available, p.unit)}
                    {p.quantity_reserved > 0 && (
                      <span className="block text-xs text-muted-foreground">{p.quantity_reserved} foglalt</span>
                    )}
                  </TableCell>
                  <TableCell>
                    <StockStatusBadge product={p} />
                  </TableCell>
                  <TableCell onClick={(e) => e.stopPropagation()}>
                    <DropdownMenu>
                      <DropdownMenuTrigger asChild>
                        <Button variant="ghost" size="icon" className="size-8" aria-label={`${p.sku} műveletek`}>
                          <MoreHorizontal />
                        </Button>
                      </DropdownMenuTrigger>
                      <DropdownMenuContent align="end">
                        <DropdownMenuItem onSelect={() => setDetailId(p.id)}>Részletek</DropdownMenuItem>
                        {canWrite && !p.is_archived && (
                          <DropdownMenuItem onSelect={() => openEdit(p.id)}>Szerkesztés</DropdownMenuItem>
                        )}
                        {canWrite &&
                          (p.is_archived ? (
                            <DropdownMenuItem onSelect={() => restore(p.id)}>Visszaállítás</DropdownMenuItem>
                          ) : (
                            <DropdownMenuItem variant="destructive" onSelect={() => askArchive(p)}>
                              Archiválás
                            </DropdownMenuItem>
                          ))}
                      </DropdownMenuContent>
                    </DropdownMenu>
                  </TableCell>
                </TableRow>
              ))
            )}
          </TableBody>
        </Table>

        <TablePagination page={page} perPage={PER_PAGE} total={total} noun="termék" onPage={setPage} />
      </Card>

      <ProductDetailSheet
        productId={detailId}
        onOpenChange={(open) => !open && setDetailId(null)}
        canWrite={canWrite}
        version={version}
        onEdit={(p) => {
          setEditing(p);
          setFormOpen(true);
        }}
        onArchive={askArchive}
        onRestore={(p) => restore(p.id)}
        onDelete={askDelete}
      />

      <ProductFormDialog
        open={formOpen}
        onOpenChange={setFormOpen}
        categories={categories.data?.data ?? []}
        product={editing}
        onSaved={(p) => {
          setFormOpen(false);
          refresh();
          if (!editing) setDetailId(p.id);
        }}
      />

      <ConfirmDialog options={confirm} onClose={() => setConfirm(null)} />
    </div>
  );
}
