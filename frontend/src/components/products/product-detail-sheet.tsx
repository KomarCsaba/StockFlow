"use client";

import { Archive, ArchiveRestore, Pencil, Trash2 } from "lucide-react";

import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Sheet, SheetContent, SheetTitle } from "@/components/ui/sheet";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useApi } from "@/hooks/use-api";
import { formatDateTime, formatHuf, formatQty } from "@/lib/format";
import { cn } from "@/lib/utils";
import type { MovementType, ProductDetail, StockMovement } from "@/types/api";

import { StockStatusBadge } from "./stock-status-badge";

const MOVEMENT_LABELS: Record<MovementType, string> = {
  receipt: "Bevételezés",
  issue: "Kiadás",
  transfer_out: "Áthelyezés ki",
  transfer_in: "Áthelyezés be",
  correction: "Korrekció",
};

interface Props {
  productId: number | null;
  onOpenChange: (open: boolean) => void;
  canWrite: boolean;
  /** Bumped by the parent after a change so the sheet refetches. */
  version: number;
  onEdit: (p: ProductDetail) => void;
  onArchive: (p: ProductDetail) => void;
  onRestore: (p: ProductDetail) => void;
  onDelete: (p: ProductDetail) => void;
}

export function ProductDetailSheet({ productId, onOpenChange, canWrite, version, ...actions }: Props) {
  const open = productId !== null;
  const detail = useApi<{ data: ProductDetail }>(open ? `/products/${productId}?v=${version}` : null);
  const moves = useApi<{ data: StockMovement[] }>(open ? `/products/${productId}/movements?limit=30&v=${version}` : null);
  const p = detail.data?.data?.id === productId ? detail.data.data : null;

  return (
    <Sheet open={open} onOpenChange={onOpenChange}>
      <SheetContent side="right" className="w-full overflow-y-auto sm:max-w-xl" aria-describedby={undefined}>
        <div className="flex flex-col gap-6 p-6">
          {!p ? (
            <>
              <SheetTitle className="sr-only">Termék betöltése</SheetTitle>
              <Skeleton className="h-7 w-2/3" />
              <Skeleton className="h-24" />
              <Skeleton className="h-48" />
            </>
          ) : (
            <>
              <div className="flex flex-col gap-2 pr-8">
                <div className="flex items-center gap-2">
                  <span className="font-mono text-sm text-muted-foreground">{p.sku}</span>
                  <StockStatusBadge product={p} />
                </div>
                <SheetTitle className="text-xl">{p.name}</SheetTitle>
                <p className="text-sm text-muted-foreground">{p.category_name ?? "Nincs kategória"}</p>
                {p.description && <p className="text-sm">{p.description}</p>}
              </div>

              <dl className="grid grid-cols-3 gap-3 text-sm">
                {[
                  ["Eladási ár", formatHuf(p.sale_price)],
                  ["Beszerzési ár", formatHuf(p.purchase_price)],
                  ["Minimum készlet", formatQty(p.reorder_level, p.unit)],
                ].map(([k, v]) => (
                  <div key={k} className="rounded-lg border p-3">
                    <dt className="text-xs text-muted-foreground">{k}</dt>
                    <dd className="mt-1 font-medium">{v}</dd>
                  </div>
                ))}
              </dl>

              {canWrite && (
                <div className="flex flex-wrap gap-2">
                  {!p.is_archived && (
                    <Button size="sm" onClick={() => actions.onEdit(p)}>
                      <Pencil /> Szerkesztés
                    </Button>
                  )}
                  {p.is_archived ? (
                    <Button size="sm" variant="outline" onClick={() => actions.onRestore(p)}>
                      <ArchiveRestore /> Visszaállítás
                    </Button>
                  ) : (
                    <Button size="sm" variant="outline" onClick={() => actions.onArchive(p)}>
                      <Archive /> Archiválás
                    </Button>
                  )}
                  {!p.has_history && (
                    <Button size="sm" variant="ghost" className="text-destructive" onClick={() => actions.onDelete(p)}>
                      <Trash2 /> Törlés
                    </Button>
                  )}
                </div>
              )}

              <section className="flex flex-col gap-2">
                <h3 className="text-sm font-semibold">Készlet raktáranként</h3>
                <div className="rounded-lg border">
                  <Table>
                    <TableHeader>
                      <TableRow>
                        <TableHead>Raktár</TableHead>
                        <TableHead className="text-right">Fizikai</TableHead>
                        <TableHead className="text-right">Foglalt</TableHead>
                        <TableHead className="text-right">Szabad</TableHead>
                      </TableRow>
                    </TableHeader>
                    <TableBody>
                      {p.stock.map((s) => (
                        <TableRow key={s.warehouse_id}>
                          <TableCell>{s.warehouse_name}</TableCell>
                          <TableCell className="text-right tabular-nums">{s.quantity_on_hand}</TableCell>
                          <TableCell className="text-right tabular-nums">{s.quantity_reserved}</TableCell>
                          <TableCell className="text-right font-medium tabular-nums">{s.quantity_available}</TableCell>
                        </TableRow>
                      ))}
                      <TableRow className="bg-muted/40 font-medium">
                        <TableCell>Összesen</TableCell>
                        <TableCell className="text-right tabular-nums">{p.quantity_on_hand}</TableCell>
                        <TableCell className="text-right tabular-nums">{p.quantity_reserved}</TableCell>
                        <TableCell className="text-right tabular-nums">{p.quantity_available}</TableCell>
                      </TableRow>
                    </TableBody>
                  </Table>
                </div>
              </section>

              <section className="flex flex-col gap-2">
                <h3 className="text-sm font-semibold">Legutóbbi készletmozgások</h3>
                {moves.loading && !moves.data ? (
                  <Skeleton className="h-32" />
                ) : !moves.data?.data.length ? (
                  <p className="rounded-lg border border-dashed p-4 text-center text-sm text-muted-foreground">
                    Ehhez a termékhez még nem tartozik készletmozgás.
                  </p>
                ) : (
                  <ul className="flex flex-col divide-y rounded-lg border">
                    {moves.data.data.map((m) => (
                      <li key={m.id} className="flex items-start justify-between gap-3 px-3 py-2.5 text-sm">
                        <div className="flex min-w-0 flex-col gap-0.5">
                          <div className="flex items-center gap-2">
                            <Badge variant="outline">{MOVEMENT_LABELS[m.movement_type]}</Badge>
                            <span className="text-xs text-muted-foreground">{m.warehouse_code}</span>
                          </div>
                          <span className="truncate text-muted-foreground">{m.reason}</span>
                          <span className="text-xs text-muted-foreground">
                            {formatDateTime(m.created_at)} · {m.created_by_name}
                          </span>
                        </div>
                        <span
                          className={cn(
                            "shrink-0 font-medium tabular-nums",
                            m.quantity > 0 ? "text-success" : "text-destructive",
                          )}
                        >
                          {m.quantity > 0 ? "+" : ""}
                          {m.quantity}
                        </span>
                      </li>
                    ))}
                  </ul>
                )}
              </section>
            </>
          )}
        </div>
      </SheetContent>
    </Sheet>
  );
}
