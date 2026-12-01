"use client";

import { Archive, ArchiveRestore, Mail, MapPin, Pencil, Phone, Trash2, User } from "lucide-react";

import { OrderStatusBadge } from "@/components/orders/order-status-badge";
import { Button } from "@/components/ui/button";
import { Sheet, SheetContent, SheetTitle } from "@/components/ui/sheet";
import { Skeleton } from "@/components/ui/skeleton";
import { Badge } from "@/components/ui/badge";
import { useApi } from "@/hooks/use-api";
import { formatDateTime, formatHuf } from "@/lib/format";
import type { PartnerDetail } from "@/types/api";

import { PartnerTypeBadge } from "./partner-type-badge";

interface Props {
  partnerId: number | null;
  onOpenChange: (open: boolean) => void;
  canWrite: boolean;
  version: number;
  onEdit: (p: PartnerDetail) => void;
  onArchive: (p: PartnerDetail) => void;
  onRestore: (p: PartnerDetail) => void;
  onDelete: (p: PartnerDetail) => void;
}

export function PartnerDetailSheet({ partnerId, onOpenChange, canWrite, version, ...actions }: Props) {
  const open = partnerId !== null;
  const detail = useApi<{ data: PartnerDetail }>(open ? `/partners/${partnerId}?v=${version}` : null);
  const p = detail.data?.data?.id === partnerId ? detail.data.data : null;
  const address = p && [p.postal_code, p.city, p.address_line].filter(Boolean).join(" ");

  return (
    <Sheet open={open} onOpenChange={onOpenChange}>
      <SheetContent side="right" className="w-full overflow-y-auto sm:max-w-xl" aria-describedby={undefined}>
        <div className="flex flex-col gap-6 p-6">
          {!p ? (
            <>
              <SheetTitle className="sr-only">Partner betöltése</SheetTitle>
              <Skeleton className="h-7 w-2/3" />
              <Skeleton className="h-32" />
              <Skeleton className="h-48" />
            </>
          ) : (
            <>
              <div className="flex flex-col gap-2 pr-8">
                <div className="flex items-center gap-2">
                  <PartnerTypeBadge type={p.partner_type} />
                  {p.is_archived && <Badge variant="secondary">Archivált</Badge>}
                </div>
                <SheetTitle className="text-xl">{p.name}</SheetTitle>
                {p.tax_number && <p className="font-mono text-sm text-muted-foreground">{p.tax_number}</p>}
              </div>

              <ul className="flex flex-col gap-2 text-sm">
                {p.contact_name && (
                  <li className="flex items-center gap-2">
                    <User className="size-4 text-muted-foreground" /> {p.contact_name}
                  </li>
                )}
                {p.email && (
                  <li className="flex items-center gap-2">
                    <Mail className="size-4 text-muted-foreground" />
                    <a className="hover:underline" href={`mailto:${p.email}`}>
                      {p.email}
                    </a>
                  </li>
                )}
                {p.phone && (
                  <li className="flex items-center gap-2">
                    <Phone className="size-4 text-muted-foreground" /> {p.phone}
                  </li>
                )}
                {address && (
                  <li className="flex items-center gap-2">
                    <MapPin className="size-4 text-muted-foreground" /> {address}
                    {p.country_code !== "HU" && ` (${p.country_code})`}
                  </li>
                )}
              </ul>
              {p.notes && <p className="rounded-lg bg-muted/50 p-3 text-sm">{p.notes}</p>}

              {p.partner_type !== "supplier" && (
                <dl className="grid grid-cols-3 gap-3 text-sm">
                  {[
                    ["Rendelések", String(p.order_count)],
                    ["Nyitott", String(p.open_order_count)],
                    ["Forgalom", formatHuf(p.revenue)],
                  ].map(([k, v]) => (
                    <div key={k} className="rounded-lg border p-3">
                      <dt className="text-xs text-muted-foreground">{k}</dt>
                      <dd className="mt-1 font-medium">{v}</dd>
                    </div>
                  ))}
                </dl>
              )}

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

              {p.partner_type !== "supplier" && (
                <section className="flex flex-col gap-2">
                  <h3 className="text-sm font-semibold">Legutóbbi rendelések</h3>
                  {p.recent_orders.length === 0 ? (
                    <p className="rounded-lg border border-dashed p-4 text-center text-sm text-muted-foreground">
                      Ennek a partnernek még nincs rendelése.
                    </p>
                  ) : (
                    <ul className="flex flex-col divide-y rounded-lg border">
                      {p.recent_orders.map((o) => (
                        <li key={o.id} className="flex items-center justify-between gap-3 px-3 py-2.5 text-sm">
                          <div className="flex flex-col gap-0.5">
                            <span className="font-mono text-xs">{o.order_number}</span>
                            <span className="text-xs text-muted-foreground">
                              {formatDateTime(o.created_at)} · {o.warehouse_code}
                            </span>
                          </div>
                          <div className="flex items-center gap-3">
                            <span className="tabular-nums">{formatHuf(o.total_amount)}</span>
                            <OrderStatusBadge status={o.status} />
                          </div>
                        </li>
                      ))}
                    </ul>
                  )}
                </section>
              )}
            </>
          )}
        </div>
      </SheetContent>
    </Sheet>
  );
}
