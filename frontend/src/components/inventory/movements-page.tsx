"use client";

import { History, Loader2, Search, Undo2, X } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { TablePagination } from "@/components/data-table/table-pagination";
import { EmptyRow, ErrorRow, SkeletonRows } from "@/components/data-table/table-states";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useApi, useDebounced } from "@/hooks/use-api";
import { api } from "@/lib/api/client";
import { errorMessage, fieldErrors } from "@/lib/api/errors";
import { useAuth } from "@/lib/auth";
import { formatDateTime } from "@/lib/format";
import { cn } from "@/lib/utils";
import type { JournalEntry, MovementType, Paginated, Warehouse } from "@/types/api";

import { MOVEMENT_LABELS, MovementTypeBadge } from "./movement-type-badge";

const ALL = "all";
const PER_PAGE = 50;
const COLS = 7;

export function MovementsPage() {
  const { user } = useAuth();
  const canWrite = user?.role === "admin" || user?.role === "staff";
  const [query, setQuery] = useState("");
  const [warehouse, setWarehouse] = useState(ALL);
  const [type, setType] = useState(ALL);
  const [page, setPage] = useState(1);
  const [version, setVersion] = useState(0);
  const [correcting, setCorrecting] = useState<JournalEntry | null>(null);

  const q = useDebounced(query.trim());
  const params = new URLSearchParams({ page: String(page), per_page: String(PER_PAGE), v: String(version) });
  if (q) params.set("q", q);
  if (warehouse !== ALL) params.set("warehouse_id", warehouse);
  if (type !== ALL) params.set("type", type);

  const journal = useApi<Paginated<JournalEntry>>(`/stock/movements?${params}`);
  const warehouses = useApi<{ data: Warehouse[] }>("/warehouses");
  const filtered = Boolean(q) || warehouse !== ALL || type !== ALL;
  const reset = (set: (v: string) => void) => (v: string) => {
    set(v);
    setPage(1);
  };

  return (
    <div className="flex flex-col gap-4">
      <p className="text-sm text-muted-foreground">
        A készletnapló csak bővíthető: a bejegyzések utólag nem módosíthatók. Hibás bevételezést korrekciós tétellel lehet
        javítani, ami hivatkozik az eredetire.
      </p>
      <div className="flex flex-col gap-3 lg:flex-row lg:items-center">
        <div className="relative flex-1 lg:max-w-sm">
          <Search className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-muted-foreground" />
          <Input
            type="search"
            value={query}
            onChange={(e) => reset(setQuery)(e.target.value)}
            placeholder="Cikkszám, terméknév vagy indoklás…"
            aria-label="Készletmozgások keresése"
            className="pl-8"
          />
        </div>
        <div className="flex flex-wrap gap-2">
          <Select value={warehouse} onValueChange={reset(setWarehouse)}>
            <SelectTrigger aria-label="Raktár" className="w-56">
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
          <Select value={type} onValueChange={reset(setType)}>
            <SelectTrigger aria-label="Mozgástípus" className="w-44">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value={ALL}>Minden típus</SelectItem>
              {(Object.keys(MOVEMENT_LABELS) as MovementType[]).map((t) => (
                <SelectItem key={t} value={t}>
                  {MOVEMENT_LABELS[t]}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          {filtered && (
            <Button
              variant="ghost"
              onClick={() => {
                setQuery("");
                setWarehouse(ALL);
                setType(ALL);
                setPage(1);
              }}
            >
              <X /> Szűrők törlése
            </Button>
          )}
        </div>
      </div>

      <Card className="gap-0 py-0">
        <Table>
          <TableHeader>
            <TableRow className="hover:bg-transparent">
              <TableHead>Időpont</TableHead>
              <TableHead>Típus</TableHead>
              <TableHead>Termék</TableHead>
              <TableHead>Raktár</TableHead>
              <TableHead className="text-right">Mennyiség</TableHead>
              <TableHead>Ok / hivatkozás</TableHead>
              <TableHead className="w-10">
                <span className="sr-only">Műveletek</span>
              </TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {journal.loading && !journal.data ? (
              <SkeletonRows cols={COLS} />
            ) : journal.error && !journal.data ? (
              <ErrorRow cols={COLS} message={errorMessage(journal.error, "A napló betöltése nem sikerült.")} onRetry={journal.reload} />
            ) : journal.data?.data.length === 0 ? (
              <EmptyRow cols={COLS} icon={History} title="Nincs találat" hint="Próbálj más szűrést." />
            ) : (
              journal.data?.data.map((m) => {
                const remaining = m.movement_type === "receipt" ? m.quantity + m.corrected_quantity : 0;
                return (
                  <TableRow key={m.id} className={cn(journal.loading && "opacity-60")}>
                    <TableCell className="text-xs text-muted-foreground">
                      {formatDateTime(m.created_at)}
                      <span className="block">{m.created_by_name}</span>
                    </TableCell>
                    <TableCell>
                      <MovementTypeBadge type={m.movement_type} />
                    </TableCell>
                    <TableCell className="max-w-64">
                      <span className="block truncate">{m.product_name}</span>
                      <span className="font-mono text-xs text-muted-foreground">{m.sku}</span>
                    </TableCell>
                    <TableCell className="font-mono text-xs">{m.warehouse_code}</TableCell>
                    <TableCell
                      className={cn(
                        "text-right font-medium tabular-nums",
                        m.quantity > 0 ? "text-success" : "text-destructive",
                      )}
                    >
                      {m.quantity > 0 ? "+" : ""}
                      {m.quantity}
                    </TableCell>
                    <TableCell className="max-w-80 text-sm whitespace-normal">
                      {m.reason}
                      <span className="block text-xs text-muted-foreground">
                        {[
                          m.partner_name,
                          m.order_number,
                          m.corrects_movement_id && `korrigálja: #${m.corrects_movement_id}`,
                          m.corrected_quantity !== 0 && `korrigálva: ${m.corrected_quantity}`,
                        ]
                          .filter(Boolean)
                          .join(" · ")}
                      </span>
                    </TableCell>
                    <TableCell>
                      {canWrite && remaining > 0 && (
                        <Button
                          variant="ghost"
                          size="icon"
                          className="size-8"
                          aria-label={`#${m.id} korrigálása`}
                          title="Korrekció"
                          onClick={() => setCorrecting(m)}
                        >
                          <Undo2 />
                        </Button>
                      )}
                    </TableCell>
                  </TableRow>
                );
              })
            )}
          </TableBody>
        </Table>
        <TablePagination page={page} perPage={PER_PAGE} total={journal.data?.meta.total ?? 0} noun="mozgás" onPage={setPage} />
      </Card>

      <CorrectionDialog
        entry={correcting}
        onOpenChange={(open) => !open && setCorrecting(null)}
        onDone={() => {
          setCorrecting(null);
          setVersion((v) => v + 1);
        }}
      />
    </div>
  );
}

function CorrectionDialog({
  entry,
  onOpenChange,
  onDone,
}: {
  entry: JournalEntry | null;
  onOpenChange: (open: boolean) => void;
  onDone: () => void;
}) {
  return (
    <Dialog open={entry !== null} onOpenChange={onOpenChange}>
      <DialogContent>{entry && <CorrectionForm key={entry.id} entry={entry} onCancel={() => onOpenChange(false)} onDone={onDone} />}</DialogContent>
    </Dialog>
  );
}

function CorrectionForm({ entry, onCancel, onDone }: { entry: JournalEntry; onCancel: () => void; onDone: () => void }) {
  const remaining = entry.quantity + entry.corrected_quantity;
  const [quantity, setQuantity] = useState(String(remaining));
  const [reason, setReason] = useState("");
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    setErrors({});
    setFormError(null);
    try {
      await api.post(`/stock/movements/${entry.id}/corrections`, { quantity, reason });
      toast.success("Korrekció rögzítve.");
      onDone();
    } catch (err) {
      const fe = fieldErrors(err);
      setErrors(fe);
      if (Object.keys(fe).length === 0) setFormError(errorMessage(err));
    } finally {
      setSaving(false);
    }
  }

  return (
    <form onSubmit={onSubmit} noValidate className="flex flex-col gap-5">
      <DialogHeader>
        <DialogTitle>Bevételezés korrekciója</DialogTitle>
        <DialogDescription>
          {entry.sku} · {entry.warehouse_code} · #{entry.id}. Az eredeti bejegyzés változatlan marad, egy új, negatív
          korrekciós tétel kerül a naplóba. Legfeljebb {remaining} db vonható vissza.
        </DialogDescription>
      </DialogHeader>
      <div className="grid gap-4 sm:grid-cols-[7rem_1fr]">
        <div className="flex flex-col gap-2">
          <Label htmlFor="corr-qty">Mennyiség</Label>
          <Input id="corr-qty" inputMode="numeric" value={quantity} onChange={(e) => setQuantity(e.target.value)} aria-invalid={Boolean(errors.quantity) || undefined} />
          {errors.quantity && <p className="text-xs text-destructive">{errors.quantity}</p>}
        </div>
        <div className="flex flex-col gap-2">
          <Label htmlFor="corr-reason">Indoklás</Label>
          <Input
            id="corr-reason"
            value={reason}
            onChange={(e) => setReason(e.target.value)}
            placeholder="pl. a tétel nem érkezett meg"
            aria-invalid={Boolean(errors.reason) || undefined}
            autoFocus
          />
          {errors.reason && <p className="text-xs text-destructive">{errors.reason}</p>}
        </div>
      </div>
      {formError && (
        <p role="alert" className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">
          {formError}
        </p>
      )}
      <DialogFooter>
        <Button type="button" variant="outline" onClick={onCancel}>
          Mégse
        </Button>
        <Button type="submit" disabled={saving}>
          {saving && <Loader2 className="animate-spin" />}
          Korrekció rögzítése
        </Button>
      </DialogFooter>
    </form>
  );
}
