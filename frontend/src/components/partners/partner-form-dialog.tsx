"use client";

import { Loader2 } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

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
import { api, ApiError } from "@/lib/api/client";
import { errorMessage, fieldErrors } from "@/lib/api/errors";
import type { PartnerDetail, PartnerType } from "@/types/api";

import { PARTNER_TYPE_LABELS } from "./partner-type-badge";

interface Props {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  partner?: PartnerDetail | null;
  onSaved: (partner: PartnerDetail) => void;
}

export function PartnerFormDialog({ open, onOpenChange, partner, onSaved }: Props) {
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-2xl">
        <PartnerForm key={partner?.id ?? "new"} partner={partner} onCancel={() => onOpenChange(false)} onSaved={onSaved} />
      </DialogContent>
    </Dialog>
  );
}

const TEXT_FIELDS = [
  "name",
  "tax_number",
  "contact_name",
  "email",
  "phone",
  "postal_code",
  "city",
  "address_line",
  "country_code",
  "notes",
] as const;

function PartnerForm({ partner, onCancel, onSaved }: Omit<Props, "open" | "onOpenChange"> & { onCancel: () => void }) {
  const [type, setType] = useState<PartnerType>(partner?.partner_type ?? "customer");
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  async function onSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const body: Record<string, unknown> = { partner_type: type };
    for (const name of TEXT_FIELDS) body[name] = f.get(name);

    setSaving(true);
    setErrors({});
    setFormError(null);
    try {
      const res = partner
        ? await api.patch<{ data: PartnerDetail }>(`/partners/${partner.id}`, body)
        : await api.post<{ data: PartnerDetail }>("/partners", body);
      toast.success(partner ? "Partner mentve." : "Partner létrehozva.");
      onSaved(res.data);
    } catch (err) {
      // 409 = üzleti szabály sérült (pl. foglalt adószám): egyetlen, egyértelmű üzenet.
      const fe = err instanceof ApiError && err.status === 409 ? {} : fieldErrors(err);
      setErrors(fe);
      if (Object.keys(fe).length === 0) setFormError(errorMessage(err));
    } finally {
      setSaving(false);
    }
  }

  const input = (name: (typeof TEXT_FIELDS)[number], label: string, props: React.ComponentProps<"input"> = {}) => (
    <div className="flex flex-col gap-2">
      <Label htmlFor={`partner-${name}`}>{label}</Label>
      <Input
        id={`partner-${name}`}
        name={name}
        defaultValue={(partner?.[name] as string | null | undefined) ?? (name === "country_code" ? "HU" : "")}
        aria-invalid={Boolean(errors[name]) || undefined}
        aria-describedby={errors[name] ? `partner-${name}-error` : undefined}
        {...props}
      />
      {errors[name] && (
        <p id={`partner-${name}-error`} className="text-xs text-destructive">
          {errors[name]}
        </p>
      )}
    </div>
  );

  return (
    <form onSubmit={onSubmit} noValidate className="flex flex-col gap-5">
      <DialogHeader>
        <DialogTitle>{partner ? "Partner szerkesztése" : "Új partner"}</DialogTitle>
        <DialogDescription>
          {partner ? partner.name : "Vevő, beszállító, vagy mindkettő. Magyar adószám formátuma: 12345678-1-12."}
        </DialogDescription>
      </DialogHeader>

      <div className="grid gap-4 sm:grid-cols-[12rem_1fr]">
        <div className="flex flex-col gap-2">
          <Label htmlFor="partner-type">Típus</Label>
          <Select value={type} onValueChange={(v) => setType(v as PartnerType)}>
            <SelectTrigger id="partner-type" className="w-full" aria-invalid={Boolean(errors.partner_type) || undefined}>
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {(Object.keys(PARTNER_TYPE_LABELS) as PartnerType[]).map((t) => (
                <SelectItem key={t} value={t}>
                  {PARTNER_TYPE_LABELS[t]}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          {errors.partner_type && <p className="text-xs text-destructive">{errors.partner_type}</p>}
        </div>
        {input("name", "Név", { required: true, autoFocus: true })}
      </div>

      <div className="grid gap-4 sm:grid-cols-2">
        {input("tax_number", "Adószám", { className: "font-mono" })}
        {input("contact_name", "Kapcsolattartó")}
        {input("email", "E-mail", { type: "email" })}
        {input("phone", "Telefon", { type: "tel" })}
      </div>

      <div className="grid gap-4 sm:grid-cols-[6rem_1fr_5rem]">
        {input("postal_code", "Irsz.")}
        {input("city", "Település")}
        {input("country_code", "Ország", { maxLength: 2, className: "uppercase" })}
      </div>
      {input("address_line", "Cím")}

      <div className="flex flex-col gap-2">
        <Label htmlFor="partner-notes">Megjegyzés</Label>
        <Textarea id="partner-notes" name="notes" rows={2} defaultValue={partner?.notes ?? ""} />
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
          {partner ? "Mentés" : "Létrehozás"}
        </Button>
      </DialogFooter>
    </form>
  );
}
