"use client";

import { MoreHorizontal, Plus, Search, UsersRound, X } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { ConfirmDialog, type ConfirmOptions } from "@/components/data-table/confirm-dialog";
import { nextSort, SortableHead, type SortState } from "@/components/data-table/sortable-head";
import { TablePagination } from "@/components/data-table/table-pagination";
import { EmptyRow, ErrorRow, SkeletonRows } from "@/components/data-table/table-states";
import { Badge } from "@/components/ui/badge";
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
import { formatHuf } from "@/lib/format";
import { cn } from "@/lib/utils";
import type { Paginated, Partner, PartnerDetail } from "@/types/api";

import { PartnerDetailSheet } from "./partner-detail-sheet";
import { PartnerFormDialog } from "./partner-form-dialog";
import { PartnerTypeBadge } from "./partner-type-badge";

type SortKey = "name" | "city" | "order_count" | "revenue";
const ALL = "all";
const PER_PAGE = 20;
const COLS = 6;

export function PartnersPage() {
  const { user } = useAuth();
  const canWrite = user?.role === "admin" || user?.role === "staff";

  const [query, setQuery] = useState("");
  const [type, setType] = useState(ALL);
  const [status, setStatus] = useState("active");
  const [sort, setSort] = useState<SortState<SortKey>>({ key: "name", order: "asc" });
  const [page, setPage] = useState(1);
  const [version, setVersion] = useState(0);

  const [detailId, setDetailId] = useState<number | null>(null);
  const [editing, setEditing] = useState<PartnerDetail | null>(null);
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
  if (type !== ALL) params.set("type", type);

  const list = useApi<Paginated<Partner>>(`/partners?${params}`);
  const total = list.data?.meta.total ?? 0;
  const filtered = Boolean(debouncedQuery) || type !== ALL || status !== "active";
  const refresh = () => setVersion((v) => v + 1);
  const onSort = (key: SortKey) => {
    setSort((s) => nextSort(s, key));
    setPage(1);
  };
  const withPageReset = (set: (v: string) => void) => (v: string) => {
    set(v);
    setPage(1);
  };

  async function load(id: number) {
    return (await api.get<{ data: PartnerDetail }>(`/partners/${id}`)).data;
  }

  async function run(action: () => Promise<unknown>, success: string) {
    try {
      await action();
      toast.success(success);
      refresh();
    } catch (err) {
      toast.error(errorMessage(err));
    }
  }

  const askArchive = (p: Pick<PartnerDetail, "id" | "name">) =>
    setConfirm({
      title: "Partner archiválása",
      description: `${p.name} eltűnik az aktív listákból, de a rendelései és szállításai megmaradnak. Bármikor visszaállítható.`,
      action: "Archiválás",
      onConfirm: () => run(() => api.post(`/partners/${p.id}/archive`), "Partner archiválva."),
    });

  const askDelete = (p: PartnerDetail) =>
    setConfirm({
      title: "Partner végleges törlése",
      description: `${p.name} még nem szerepelt rendelésben vagy szállításban, ezért véglegesen törölhető. Ez nem vonható vissza.`,
      action: "Törlés",
      destructive: true,
      onConfirm: () =>
        run(async () => {
          await api.delete(`/partners/${p.id}`);
          setDetailId(null);
        }, "Partner törölve."),
    });

  const restore = (id: number) => run(() => api.post(`/partners/${id}/unarchive`), "Partner visszaállítva.");

  async function openEdit(id: number) {
    try {
      setEditing(await load(id));
      setFormOpen(true);
    } catch (err) {
      toast.error(errorMessage(err));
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
            onChange={(e) => withPageReset(setQuery)(e.target.value)}
            placeholder="Név, adószám, település, kapcsolattartó…"
            aria-label="Partnerek keresése"
            className="pl-8"
          />
        </div>
        <div className="flex flex-wrap gap-2">
          <Select value={type} onValueChange={withPageReset(setType)}>
            <SelectTrigger aria-label="Partnertípus" className="w-40">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value={ALL}>Minden partner</SelectItem>
              <SelectItem value="customer">Vevők</SelectItem>
              <SelectItem value="supplier">Beszállítók</SelectItem>
            </SelectContent>
          </Select>
          <Select value={status} onValueChange={withPageReset(setStatus)}>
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
                setType(ALL);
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
            <Plus /> Új partner
          </Button>
        )}
      </div>

      <Card className="gap-0 py-0">
        <Table>
          <TableHeader>
            <TableRow className="hover:bg-transparent">
              <SortableHead label="Partner" sortKey="name" sort={sort} onSort={onSort} />
              <TableHead>Típus</TableHead>
              <SortableHead label="Település" sortKey="city" sort={sort} onSort={onSort} className="hidden md:table-cell" />
              <SortableHead label="Rendelések" sortKey="order_count" sort={sort} onSort={onSort} align="right" />
              <SortableHead label="Forgalom" sortKey="revenue" sort={sort} onSort={onSort} align="right" />
              <TableHead className="w-10">
                <span className="sr-only">Műveletek</span>
              </TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {list.loading && !list.data ? (
              <SkeletonRows cols={COLS} />
            ) : list.error && !list.data ? (
              <ErrorRow cols={COLS} message={errorMessage(list.error, "A partnerek betöltése nem sikerült.")} onRetry={list.reload} />
            ) : list.data?.data.length === 0 ? (
              <EmptyRow
                cols={COLS}
                icon={UsersRound}
                title={filtered ? "Nincs találat" : "Még nincs partner"}
                hint={filtered ? "Próbálj más keresőszót, vagy töröld a szűrőket." : "Vedd fel az első vevőt vagy beszállítót."}
              />
            ) : (
              list.data?.data.map((p) => (
                <TableRow
                  key={p.id}
                  className={cn("cursor-pointer", list.loading && "opacity-60", p.is_archived && "text-muted-foreground")}
                  onClick={() => setDetailId(p.id)}
                >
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
                    <span className="block text-xs text-muted-foreground">
                      {[p.contact_name, p.tax_number].filter(Boolean).join(" · ") || "—"}
                    </span>
                  </TableCell>
                  <TableCell>
                    <div className="flex gap-1">
                      <PartnerTypeBadge type={p.partner_type} />
                      {p.is_archived && <Badge variant="secondary">Archivált</Badge>}
                    </div>
                  </TableCell>
                  <TableCell className="hidden md:table-cell">{p.city ?? "—"}</TableCell>
                  <TableCell className="text-right tabular-nums">
                    {p.order_count}
                    {p.open_order_count > 0 && (
                      <span className="block text-xs text-muted-foreground">{p.open_order_count} nyitott</span>
                    )}
                  </TableCell>
                  <TableCell className="text-right tabular-nums">{formatHuf(p.revenue)}</TableCell>
                  <TableCell onClick={(e) => e.stopPropagation()}>
                    <DropdownMenu>
                      <DropdownMenuTrigger asChild>
                        <Button variant="ghost" size="icon" className="size-8" aria-label={`${p.name} műveletek`}>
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
        <TablePagination page={page} perPage={PER_PAGE} total={total} noun="partner" onPage={setPage} />
      </Card>

      <PartnerDetailSheet
        partnerId={detailId}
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

      <PartnerFormDialog
        open={formOpen}
        onOpenChange={setFormOpen}
        partner={editing}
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
