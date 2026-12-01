"use client";

import { Loader2, Plus, Trash2 } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { ProductPicker, type PickedProduct } from "@/components/inventory/product-picker";
import { Button } from "@/components/ui/button";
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
import { Textarea } from "@/components/ui/textarea";
import { useApi } from "@/hooks/use-api";
import { api, ApiError } from "@/lib/api/client";
import { errorMessage, fieldErrors } from "@/lib/api/errors";
import { formatHuf } from "@/lib/format";
import type { OrderDetail, Paginated, Partner, Warehouse } from "@/types/api";

import { insufficientStockMessage } from "./order-messages";

interface Props {
  open: boolean;
  /** null: új rendelés; egyébként a szerkesztendő piszkozat. */
  order: OrderDetail | null;
  onOpenChange: (open: boolean) => void;
  onSaved: (order: OrderDetail) => void;
}

export function OrderFormDialog({ open, order, onOpenChange, onSaved }: Props) {
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-3xl">
        {open && (
          <OrderForm key={order?.id ?? "new"} order={order} onCancel={() => onOpenChange(false)} onSaved={onSaved} />
        )}
      </DialogContent>
    </Dialog>
  );
}

interface Line {
  key: number;
  product: PickedProduct | null;
  quantity: string;
  unitPrice: string;
}

let nextKey = 1;
const emptyLine = (): Line => ({ key: nextKey++, product: null, quantity: "1", unitPrice: "" });

function OrderForm({ order, onCancel, onSaved }: { order: OrderDetail | null; onCancel: () => void; onSaved: Props["onSaved"] }) {
  const customers = useApi<Paginated<Partner>>("/partners?type=customer&status=active&per_page=100");
  const warehouses = useApi<{ data: Warehouse[] }>("/warehouses");

  const [customer, setCustomer] = useState(order ? String(order.customer_id) : "");
  const [warehouse, setWarehouse] = useState(order ? String(order.warehouse_id) : "");
  const [notes, setNotes] = useState(order?.notes ?? "");
  const [lines, setLines] = useState<Line[]>(() =>
    order
      ? order.items.map((i) => ({
          key: nextKey++,
          product: { id: i.product_id, sku: i.sku, name: i.product_name, unit: i.unit, sale_price: i.unit_price },
          quantity: String(i.quantity),
          unitPrice: i.unit_price,
        }))
      : [emptyLine()],
  );
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [saving, setSaving] = useState<"save" | "confirm" | null>(null);

  const activeWarehouses = warehouses.data?.data.filter((w) => w.is_active) ?? [];
  const warehouseValue = warehouse || (activeWarehouses[0] ? String(activeWarehouses[0].id) : "");
  // Egy régi piszkozat archivált vevőjének is meg kell jelennie a listában.
  const customerOptions = customers.data?.data ?? [];
  const showCurrentCustomer = order && !customerOptions.some((c) => c.id === order.customer_id);

  const update = (key: number, patch: Partial<Line>) =>
    setLines((ls) => ls.map((l) => (l.key === key ? { ...l, ...patch } : l)));

  // Csak megjelenítéshez: a tárolt sorösszegeket és a végösszeget a szerver számolja.
  const preview = lines.reduce((sum, l) => {
    const q = Number(l.quantity);
    const p = Number(l.unitPrice || l.product?.sale_price || 0);
    return Number.isFinite(q * p) ? sum + q * p : sum;
  }, 0);

  async function submit(mode: "save" | "confirm") {
    const body = {
      customer_id: customer ? Number(customer) : null,
      warehouse_id: warehouseValue ? Number(warehouseValue) : null,
      notes,
      lines: lines.map((l) => ({
        product_id: l.product?.id ?? null,
        quantity: l.quantity.trim(),
        ...(l.unitPrice.trim() ? { unit_price: l.unitPrice.trim().replace(",", ".") } : {}),
      })),
    };

    setSaving(mode);
    setErrors({});
    setFormError(null);
    let saved: OrderDetail;
    try {
      saved = order
        ? (await api.patch<{ data: OrderDetail }>(`/orders/${order.id}`, body)).data
        : (await api.post<{ data: OrderDetail }>("/orders", body)).data;
    } catch (err) {
      const fe = fieldErrors(err);
      setErrors(fe);
      if (Object.keys(fe).length === 0) setFormError(errorMessage(err));
      else if (fe.lines) setFormError("Adj meg legalább egy tételt.");
      setSaving(null);
      return;
    }

    if (mode === "save") {
      toast.success(order ? "Rendelés mentve." : `${saved.order_number} piszkozat létrehozva.`);
      setSaving(null);
      onSaved(saved);
      return;
    }
    try {
      const confirmed = (await api.post<{ data: OrderDetail }>(`/orders/${saved.id}/confirm`)).data;
      toast.success(`${confirmed.order_number} visszaigazolva, a készlet lefoglalva.`);
      onSaved(confirmed);
    } catch (err) {
      // A piszkozat mindenképp mentésre kerül; megmondjuk, miért nem sikerült visszaigazolni.
      toast.error(
        `${saved.order_number} piszkozatként mentve, de nem igazolható vissza: ` +
          (err instanceof ApiError && err.code === "insufficient_stock" ? insufficientStockMessage(err) : errorMessage(err)),
      );
      onSaved(saved);
    } finally {
      setSaving(null);
    }
  }

  const err = (k: string) => errors[k] && <p className="text-xs text-destructive">{errors[k]}</p>;

  return (
    <form
      noValidate
      className="flex flex-col gap-5"
      onSubmit={(e) => {
        e.preventDefault();
        submit("save");
      }}
    >
      <DialogHeader>
        <DialogTitle>{order ? `${order.order_number} szerkesztése` : "Új rendelés"}</DialogTitle>
        <DialogDescription>
          A piszkozat még nem foglal készletet. Visszaigazoláskor a rendszer egy tranzakcióban lefoglalja az összes tételt a
          kiválasztott raktárban, vagy egyiket sem.
        </DialogDescription>
      </DialogHeader>

      <div className="grid gap-4 sm:grid-cols-2">
        <div className="flex flex-col gap-2">
          <Label htmlFor="order-customer">Vevő</Label>
          <Select value={customer} onValueChange={setCustomer}>
            <SelectTrigger id="order-customer" className="w-full" aria-invalid={Boolean(errors.customer_id) || undefined}>
              <SelectValue placeholder="Válassz vevőt…" />
            </SelectTrigger>
            <SelectContent>
              {showCurrentCustomer && <SelectItem value={String(order.customer_id)}>{order.customer_name}</SelectItem>}
              {customerOptions.map((c) => (
                <SelectItem key={c.id} value={String(c.id)}>
                  {c.name}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          {err("customer_id")}
        </div>
        <div className="flex flex-col gap-2">
          <Label htmlFor="order-warehouse">Kiszolgáló raktár</Label>
          <Select value={warehouseValue} onValueChange={setWarehouse}>
            <SelectTrigger id="order-warehouse" className="w-full" aria-invalid={Boolean(errors.warehouse_id) || undefined}>
              <SelectValue placeholder="Raktár…" />
            </SelectTrigger>
            <SelectContent>
              {activeWarehouses.map((w) => (
                <SelectItem key={w.id} value={String(w.id)}>
                  {w.name}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          {err("warehouse_id")}
        </div>
      </div>

      <div className="flex flex-col gap-2">
        <div className="hidden grid-cols-[1fr_5.5rem_8rem_2.25rem] gap-2 text-sm font-medium sm:grid">
          <span>Termék</span>
          <span>Mennyiség</span>
          <span>Egységár (Ft)</span>
        </div>
        {lines.map((line, i) => (
          <div key={line.key} className="grid grid-cols-[1fr_5.5rem_8rem_2.25rem] items-start gap-2">
            <div>
              <ProductPicker
                value={line.product}
                onChange={(product) => update(line.key, { product, unitPrice: product?.sale_price ?? "" })}
                invalid={Boolean(errors[`lines.${i}.product_id`])}
                id={`order-line-${i}`}
              />
              {err(`lines.${i}.product_id`)}
            </div>
            <div>
              <Input
                inputMode="numeric"
                aria-label="Mennyiség"
                value={line.quantity}
                onChange={(e) => update(line.key, { quantity: e.target.value })}
                aria-invalid={Boolean(errors[`lines.${i}.quantity`]) || undefined}
              />
              {err(`lines.${i}.quantity`)}
            </div>
            <div>
              <Input
                inputMode="decimal"
                aria-label="Egységár"
                value={line.unitPrice}
                placeholder="listaár"
                onChange={(e) => update(line.key, { unitPrice: e.target.value })}
                aria-invalid={Boolean(errors[`lines.${i}.unit_price`]) || undefined}
              />
              {err(`lines.${i}.unit_price`)}
            </div>
            <Button
              type="button"
              variant="ghost"
              size="icon"
              aria-label="Tétel törlése"
              disabled={lines.length === 1}
              onClick={() => setLines((ls) => ls.filter((l) => l.key !== line.key))}
            >
              <Trash2 />
            </Button>
          </div>
        ))}
        <div className="flex items-center justify-between gap-2">
          <Button type="button" variant="outline" size="sm" onClick={() => setLines((ls) => [...ls, emptyLine()])}>
            <Plus /> Tétel hozzáadása
          </Button>
          <p className="text-sm text-muted-foreground">
            Várható végösszeg: <span className="font-medium text-foreground tabular-nums">{formatHuf(preview)}</span>
          </p>
        </div>
      </div>

      <div className="flex flex-col gap-2">
        <Label htmlFor="order-notes">Megjegyzés</Label>
        <Textarea id="order-notes" rows={2} value={notes} onChange={(e) => setNotes(e.target.value)} />
        {err("notes")}
      </div>

      {formError && (
        <p role="alert" className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">
          {formError}
        </p>
      )}

      <DialogFooter>
        <Button type="button" variant="ghost" onClick={onCancel}>
          Mégse
        </Button>
        <Button type="submit" variant="outline" disabled={saving !== null}>
          {saving === "save" && <Loader2 className="animate-spin" />}
          Mentés piszkozatként
        </Button>
        <Button type="button" disabled={saving !== null} onClick={() => submit("confirm")}>
          {saving === "confirm" && <Loader2 className="animate-spin" />}
          Mentés és visszaigazolás
        </Button>
      </DialogFooter>
    </form>
  );
}
