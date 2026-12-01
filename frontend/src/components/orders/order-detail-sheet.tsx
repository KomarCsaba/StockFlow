"use client";

import { Ban, CheckCircle2, PackageCheck, Pencil, Play, Trash2, TriangleAlert, Warehouse } from "lucide-react";

import { Button } from "@/components/ui/button";
import { Sheet, SheetContent, SheetTitle } from "@/components/ui/sheet";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useApi } from "@/hooks/use-api";
import { errorMessage } from "@/lib/api/errors";
import { formatDateTime, formatHuf, formatQty } from "@/lib/format";
import type { OrderAction, OrderDetail, OrderItem } from "@/types/api";

import { ORDER_EVENT_LABELS } from "./order-messages";
import { OrderStatusBadge } from "./order-status-badge";

interface Props {
  orderId: number | null;
  onOpenChange: (open: boolean) => void;
  canWrite: boolean;
  version: number;
  busy: boolean;
  onAction: (action: OrderAction, order: OrderDetail) => void;
}

const BUTTONS: { action: OrderAction; label: string; icon: typeof Play; variant: "default" | "outline" | "ghost" }[] = [
  { action: "confirm", label: "Visszaigazolás és foglalás", icon: CheckCircle2, variant: "default" },
  { action: "start", label: "Komissiózás indítása", icon: Play, variant: "outline" },
  { action: "fulfil", label: "Teljesítés (kiadás)", icon: PackageCheck, variant: "default" },
  { action: "update", label: "Szerkesztés", icon: Pencil, variant: "outline" },
  { action: "cancel", label: "Visszavonás", icon: Ban, variant: "ghost" },
  { action: "delete", label: "Piszkozat törlése", icon: Trash2, variant: "ghost" },
];

export function OrderDetailSheet({ orderId, onOpenChange, canWrite, version, busy, onAction }: Props) {
  const open = orderId !== null;
  const detail = useApi<{ data: OrderDetail }>(open ? `/orders/${orderId}?v=${version}` : null);
  const o = detail.data?.data?.id === orderId ? detail.data.data : null;
  const draft = o?.status === "draft";

  return (
    <Sheet open={open} onOpenChange={onOpenChange}>
      <SheetContent side="right" className="w-full overflow-y-auto sm:max-w-2xl" aria-describedby={undefined}>
        <div className="flex flex-col gap-6 p-6">
          {detail.error && !o ? (
            <>
              <SheetTitle>Rendelés</SheetTitle>
              <p className="text-sm text-destructive">{errorMessage(detail.error, "A rendelés betöltése nem sikerült.")}</p>
            </>
          ) : !o ? (
            <>
              <SheetTitle className="sr-only">Rendelés betöltése</SheetTitle>
              <Skeleton className="h-7 w-2/3" />
              <Skeleton className="h-24" />
              <Skeleton className="h-48" />
            </>
          ) : (
            <>
              <div className="flex flex-col gap-2 pr-8">
                <div className="flex items-center gap-2">
                  <OrderStatusBadge status={o.status} />
                  <span className="text-xs text-muted-foreground">
                    {formatDateTime(o.created_at)} · {o.created_by_name}
                  </span>
                </div>
                <SheetTitle className="font-mono text-xl">{o.order_number}</SheetTitle>
                <p className="text-sm">{o.customer_name}</p>
                <p className="flex items-center gap-1.5 text-sm text-muted-foreground">
                  <Warehouse className="size-4" /> {o.warehouse_name}
                </p>
              </div>

              {o.notes && <p className="rounded-lg bg-muted/50 p-3 text-sm">{o.notes}</p>}

              {canWrite && o.actions.length > 0 && (
                <div className="flex flex-wrap gap-2">
                  {BUTTONS.filter((b) => o.actions.includes(b.action)).map(({ action, label, icon: Icon, variant }) => (
                    <Button
                      key={action}
                      size="sm"
                      variant={variant}
                      disabled={busy}
                      className={action === "cancel" || action === "delete" ? "text-destructive" : undefined}
                      onClick={() => onAction(action, o)}
                    >
                      <Icon /> {label}
                    </Button>
                  ))}
                </div>
              )}

              <section className="flex flex-col gap-2">
                <h3 className="text-sm font-semibold">Tételek</h3>
                <div className="rounded-lg border">
                  <Table>
                    <TableHeader>
                      <TableRow className="hover:bg-transparent">
                        <TableHead>Termék</TableHead>
                        <TableHead className="text-right">Menny.</TableHead>
                        <TableHead className="text-right">Egységár</TableHead>
                        <TableHead className="text-right">Összesen</TableHead>
                      </TableRow>
                    </TableHeader>
                    <TableBody>
                      {o.items.map((i) => (
                        <TableRow key={i.id}>
                          <TableCell className="max-w-64">
                            <span className="block truncate">{i.product_name}</span>
                            <span className="font-mono text-xs text-muted-foreground">{i.sku}</span>
                            <StockHint item={i} draft={draft} status={o.status} />
                          </TableCell>
                          <TableCell className="text-right tabular-nums">{formatQty(i.quantity, i.unit)}</TableCell>
                          <TableCell className="text-right tabular-nums">{formatHuf(i.unit_price)}</TableCell>
                          <TableCell className="text-right font-medium tabular-nums">{formatHuf(i.line_total)}</TableCell>
                        </TableRow>
                      ))}
                      <TableRow className="hover:bg-transparent">
                        <TableCell colSpan={3} className="text-right font-medium">
                          Végösszeg
                        </TableCell>
                        <TableCell className="text-right text-base font-semibold tabular-nums">{formatHuf(o.total_amount)}</TableCell>
                      </TableRow>
                    </TableBody>
                  </Table>
                </div>
              </section>

              <section className="flex flex-col gap-2">
                <h3 className="text-sm font-semibold">Előzmények</h3>
                <ol className="flex flex-col gap-3 border-l pl-4">
                  {o.events.map((e) => (
                    <li key={e.id} className="relative text-sm">
                      <span className="absolute top-1.5 -left-[21px] size-2.5 rounded-full border-2 border-background bg-primary" />
                      <p className="font-medium">{ORDER_EVENT_LABELS[e.event_type] ?? e.event_type}</p>
                      <p className="text-xs text-muted-foreground">
                        {formatDateTime(e.created_at)}
                        {e.user_name && ` · ${e.user_name}`}
                        {typeof e.payload.reason === "string" && ` · ${e.payload.reason}`}
                      </p>
                    </li>
                  ))}
                  {o.events.length === 0 && (
                    <li className="text-sm text-muted-foreground">
                      Mintaadat: az előzmények a felületen végzett műveletektől kezdve jelennek meg.
                    </li>
                  )}
                </ol>
              </section>
            </>
          )}
        </div>
      </SheetContent>
    </Sheet>
  );
}

/** Reservation state of a line, or for drafts whether confirming would succeed right now. */
function StockHint({ item, draft, status }: { item: OrderItem; draft: boolean; status: OrderDetail["status"] }) {
  if (item.reserved_for_order) {
    return <span className="block text-xs text-emerald-600 dark:text-emerald-400">{item.reserved_for_order} db lefoglalva</span>;
  }
  if (!draft || status !== "draft") return null;
  const free = item.quantity_on_hand - item.quantity_reserved;
  if (free >= item.quantity) {
    return <span className="block text-xs text-muted-foreground">{free} db szabad a raktárban</span>;
  }
  return (
    <span className="flex items-center gap-1 text-xs text-amber-600 dark:text-amber-400">
      <TriangleAlert className="size-3" /> csak {Math.max(free, 0)} db szabad
    </span>
  );
}
