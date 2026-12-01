"use client";

import {
  ArrowDown,
  ArrowUp,
  ArrowUpDown,
  ChevronLeft,
  ChevronRight,
  MoreHorizontal,
  PackageSearch,
  Plus,
  Search,
  X,
} from "lucide-react";
import { useSearchParams } from "next/navigation";
import { useState } from "react";
import { toast } from "sonner";

import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "@/components/ui/alert-dialog";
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
import { Skeleton } from "@/components/ui/skeleton";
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
type Confirm = { kind: "archive" | "delete"; product: ProductDetail } | null;

const ALL = "all";
const PER_PAGE = 20;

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
  const [sort, setSort] = useState<{ key: SortKey; order: "asc" | "desc" }>({ key: "sku", order: "asc" });
  const [page, setPage] = useState(1);
  const [version, setVersion] = useState(0);

  const [detailId, setDetailId] = useState<number | null>(null);
  const [editing, setEditing] = useState<ProductDetail | null>(null);
  const [formOpen, setFormOpen] = useState(false);
  const [confirm, setConfirm] = useState<Confirm>(null);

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
  const pages = Math.max(1, Math.ceil(total / PER_PAGE));
  const filtered = Boolean(debouncedQuery) || category !== ALL || stockStatus !== ALL || status !== "active";

  const refresh = () => setVersion((v) => v + 1);
  const resetPage = <T,>(set: (v: T) => void) => (v: T) => {
    set(v);
    setPage(1);
  };

  function toggleSort(key: SortKey) {
    setSort((s) => ({ key, order: s.key === key && s.order === "asc" ? "desc" : "asc" }));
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

  async function openConfirm(kind: "archive" | "delete", id: number) {
    try {
      setConfirm({ kind, product: await loadDetail(id) });
    } catch (err) {
      toast.error(errorMessage(err));
    }
  }

  async function restore(id: number) {
    try {
      await api.post(`/products/${id}/unarchive`);
      toast.success("Termék visszaállítva.");
      refresh();
    } catch (err) {
      toast.error(errorMessage(err));
    }
  }

  async function runConfirm() {
    if (!confirm) return;
    const { kind, product } = confirm;
    try {
      if (kind === "archive") {
        await api.post(`/products/${product.id}/archive`);
        toast.success(`${product.sku} archiválva.`);
      } else {
        await api.delete(`/products/${product.id}`);
        toast.success(`${product.sku} törölve.`);
        setDetailId(null);
      }
      refresh();
    } catch (err) {
      toast.error(errorMessage(err));
    } finally {
      setConfirm(null);
    }
  }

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
              Array.from({ length: 8 }).map((_, i) => (
                <TableRow key={i}>
                  {Array.from({ length: 6 }).map((__, j) => (
                    <TableCell key={j}>
                      <Skeleton className="h-5 w-full" />
                    </TableCell>
                  ))}
                </TableRow>
              ))
            ) : list.error && !list.data ? (
              <TableRow>
                <TableCell colSpan={6} className="py-12 text-center">
                  <p className="text-sm text-destructive">{errorMessage(list.error, "A termékek betöltése nem sikerült.")}</p>
                  <Button variant="outline" size="sm" className="mt-3" onClick={list.reload}>
                    Újrapróbálás
                  </Button>
                </TableCell>
              </TableRow>
            ) : list.data?.data.length === 0 ? (
              <TableRow className="hover:bg-transparent">
                <TableCell colSpan={6} className="py-16 text-center">
                  <PackageSearch className="mx-auto size-8 text-muted-foreground" />
                  <p className="mt-3 font-medium">{filtered ? "Nincs találat" : "Még nincs termék"}</p>
                  <p className="mt-1 text-sm whitespace-normal text-muted-foreground">
                    {filtered
                      ? "Próbálj más keresőszót, vagy töröld a szűrőket."
                      : "Hozd létre az első terméket az „Új termék” gombbal."}
                  </p>
                </TableCell>
              </TableRow>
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
                            <DropdownMenuItem variant="destructive" onSelect={() => openConfirm("archive", p.id)}>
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

        <div className="flex items-center justify-between gap-2 border-t px-4 py-3 text-sm text-muted-foreground">
          <span aria-live="polite">
            {total === 0
              ? "0 termék"
              : `${(page - 1) * PER_PAGE + 1}–${Math.min(page * PER_PAGE, total)} / ${total} termék`}
          </span>
          <div className="flex items-center gap-2">
            <span className="hidden sm:inline">
              {page}. oldal / {pages}
            </span>
            <Button
              variant="outline"
              size="icon"
              className="size-8"
              disabled={page <= 1}
              onClick={() => setPage((p) => p - 1)}
              aria-label="Előző oldal"
            >
              <ChevronLeft />
            </Button>
            <Button
              variant="outline"
              size="icon"
              className="size-8"
              disabled={page >= pages}
              onClick={() => setPage((p) => p + 1)}
              aria-label="Következő oldal"
            >
              <ChevronRight />
            </Button>
          </div>
        </div>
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
        onArchive={(p) => setConfirm({ kind: "archive", product: p })}
        onRestore={(p) => restore(p.id)}
        onDelete={(p) => setConfirm({ kind: "delete", product: p })}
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

      <AlertDialog open={confirm !== null} onOpenChange={(open) => !open && setConfirm(null)}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>
              {confirm?.kind === "delete" ? "Termék végleges törlése" : "Termék archiválása"}
            </AlertDialogTitle>
            <AlertDialogDescription>
              {confirm?.kind === "delete"
                ? `A(z) ${confirm.product.sku} még sosem szerepelt készletmozgásban vagy rendelésben, ezért véglegesen törölhető. Ez nem vonható vissza.`
                : `A(z) ${confirm?.product.sku} eltűnik az aktív listákból, de a korábbi mozgásai és rendelései megmaradnak. Bármikor visszaállítható.`}
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Mégse</AlertDialogCancel>
            <AlertDialogAction
              className={cn(confirm?.kind === "delete" && "bg-destructive text-white hover:bg-destructive/90")}
              onClick={runConfirm}
            >
              {confirm?.kind === "delete" ? "Törlés" : "Archiválás"}
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
}

function SortableHead({
  label,
  sortKey,
  sort,
  onSort,
  align,
}: {
  label: string;
  sortKey: SortKey;
  sort: { key: SortKey; order: "asc" | "desc" };
  onSort: (key: SortKey) => void;
  align?: "right";
}) {
  const active = sort.key === sortKey;
  const Icon = !active ? ArrowUpDown : sort.order === "asc" ? ArrowUp : ArrowDown;
  return (
    <TableHead
      aria-sort={active ? (sort.order === "asc" ? "ascending" : "descending") : "none"}
      className={cn(align === "right" && "text-right")}
    >
      <button
        type="button"
        onClick={() => onSort(sortKey)}
        className={cn(
          "inline-flex items-center gap-1 rounded-sm outline-none hover:text-foreground focus-visible:ring-[3px] focus-visible:ring-ring/50",
          active && "text-foreground",
        )}
      >
        {label}
        <Icon className="size-3.5" />
      </button>
    </TableHead>
  );
}
