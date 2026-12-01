"use client";

import { Loader2 } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { api } from "@/lib/api/client";
import { errorMessage, fieldErrors } from "@/lib/api/errors";
import { ROLE_LABELS, useAuth } from "@/lib/auth";
import type { User } from "@/types/api";

export function AccountSettings() {
  const { user } = useAuth();
  if (!user) return null;
  return (
    <div className="grid gap-4 lg:grid-cols-2">
      <ProfileCard user={user} />
      <PasswordCard />
    </div>
  );
}

function ProfileCard({ user }: { user: User }) {
  const { setUser } = useAuth();
  const [name, setName] = useState(user.full_name);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    setError(null);
    try {
      const res = await api.patch<{ user: User }>("/auth/me", { full_name: name });
      setUser(res.user);
      toast.success("Profil mentve.");
    } catch (err) {
      setError(fieldErrors(err).full_name ?? errorMessage(err));
    } finally {
      setSaving(false);
    }
  }

  return (
    <Card>
      <form onSubmit={onSubmit} noValidate className="flex h-full flex-col gap-6">
        <CardHeader>
          <CardTitle>Profil</CardTitle>
          <CardDescription>Az e-mail-címet és a szerepkört adminisztrátor módosíthatja.</CardDescription>
        </CardHeader>
        <CardContent className="flex flex-col gap-4">
          <div className="flex flex-col gap-2">
            <Label htmlFor="profile-name">Teljes név</Label>
            <Input id="profile-name" value={name} onChange={(e) => setName(e.target.value)} aria-invalid={Boolean(error) || undefined} />
            {error && <p className="text-xs text-destructive">{error}</p>}
          </div>
          <dl className="grid grid-cols-[8rem_1fr] gap-y-2 text-sm">
            <dt className="text-muted-foreground">E-mail</dt>
            <dd>{user.email}</dd>
            <dt className="text-muted-foreground">Szerepkör</dt>
            <dd>
              <Badge variant="secondary">{ROLE_LABELS[user.role]}</Badge>
            </dd>
          </dl>
        </CardContent>
        <CardFooter className="mt-auto">
          <Button type="submit" disabled={saving || name.trim() === user.full_name}>
            {saving && <Loader2 className="animate-spin" />} Mentés
          </Button>
        </CardFooter>
      </form>
    </Card>
  );
}

function PasswordCard() {
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [repeat, setRepeat] = useState("");
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [saving, setSaving] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (next !== repeat) {
      setErrors({ repeat: "A két új jelszó nem egyezik." });
      return;
    }
    setSaving(true);
    setErrors({});
    try {
      await api.post("/auth/password", { current_password: current, new_password: next });
      toast.success("Jelszó módosítva. A többi eszközön újra be kell jelentkezni.");
      setCurrent("");
      setNext("");
      setRepeat("");
    } catch (err) {
      const fe = fieldErrors(err);
      setErrors(Object.keys(fe).length ? fe : { form: errorMessage(err) });
    } finally {
      setSaving(false);
    }
  }

  const field = (id: string, label: string, value: string, set: (v: string) => void, key: string, auto: string) => (
    <div className="flex flex-col gap-2">
      <Label htmlFor={id}>{label}</Label>
      <Input
        id={id}
        type="password"
        autoComplete={auto}
        value={value}
        onChange={(e) => set(e.target.value)}
        aria-invalid={Boolean(errors[key]) || undefined}
      />
      {errors[key] && <p className="text-xs text-destructive">{errors[key]}</p>}
    </div>
  );

  return (
    <Card>
      <form onSubmit={onSubmit} noValidate className="flex h-full flex-col gap-6">
        <CardHeader>
          <CardTitle>Jelszó módosítása</CardTitle>
          <CardDescription>Legalább 10 karakter. Módosítás után a többi eszközön lévő munkamenetek megszűnnek.</CardDescription>
        </CardHeader>
        <CardContent className="flex flex-col gap-4">
          {field("pw-current", "Jelenlegi jelszó", current, setCurrent, "current_password", "current-password")}
          {field("pw-new", "Új jelszó", next, setNext, "new_password", "new-password")}
          {field("pw-repeat", "Új jelszó még egyszer", repeat, setRepeat, "repeat", "new-password")}
          {errors.form && (
            <p role="alert" className="text-sm text-destructive">
              {errors.form}
            </p>
          )}
        </CardContent>
        <CardFooter className="mt-auto">
          <Button type="submit" disabled={saving || !current || !next || !repeat}>
            {saving && <Loader2 className="animate-spin" />} Jelszó módosítása
          </Button>
        </CardFooter>
      </form>
    </Card>
  );
}
