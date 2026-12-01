"use client";

import { KeyRound, Loader2, MoreHorizontal, Plus, Search, UserRound } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { ConfirmDialog, type ConfirmOptions } from "@/components/data-table/confirm-dialog";
import { EmptyRow, ErrorRow, SkeletonRows } from "@/components/data-table/table-states";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useApi, useDebounced } from "@/hooks/use-api";
import { api } from "@/lib/api/client";
import { errorMessage, fieldErrors } from "@/lib/api/errors";
import { ROLE_LABELS, useAuth } from "@/lib/auth";
import { formatDateTime } from "@/lib/format";
import { cn } from "@/lib/utils";
import type { Role, User } from "@/types/api";

const COLS = 5;

export function UsersAdmin() {
  const { user: me } = useAuth();
  const [query, setQuery] = useState("");
  const [version, setVersion] = useState(0);
  const [editing, setEditing] = useState<User | "new" | null>(null);
  const [resetting, setResetting] = useState<User | null>(null);
  const [confirm, setConfirm] = useState<ConfirmOptions | null>(null);

  const q = useDebounced(query.trim());
  const list = useApi<{ data: User[] }>(`/users?${new URLSearchParams({ ...(q ? { q } : {}), v: String(version) })}`);
  const refresh = () => setVersion((v) => v + 1);

  async function setActive(u: User, active: boolean) {
    try {
      await api.patch(`/users/${u.id}`, { is_active: active });
      toast.success(active ? `${u.full_name} újra aktív.` : `${u.full_name} letiltva, a munkamenetei megszűntek.`);
      refresh();
    } catch (err) {
      toast.error(errorMessage(err));
    }
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle>Felhasználók</CardTitle>
        <CardDescription>
          Szerepkörök: az adminisztrátor mindent kezel, a munkatárs rögzít és módosít, a megtekintő csak olvas.
        </CardDescription>
        <CardAction>
          <Button onClick={() => setEditing("new")}>
            <Plus /> Új felhasználó
          </Button>
        </CardAction>
      </CardHeader>
      <CardContent className="flex flex-col gap-4">
        <div className="relative max-w-sm">
          <Search className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-muted-foreground" />
          <Input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Név vagy e-mail…"
            aria-label="Felhasználók keresése"
            className="pl-8"
          />
        </div>
        <div className="rounded-lg border">
          <Table>
            <TableHeader>
              <TableRow className="hover:bg-transparent">
                <TableHead>Név</TableHead>
                <TableHead>Szerepkör</TableHead>
                <TableHead>Állapot</TableHead>
                <TableHead className="hidden md:table-cell">Utolsó belépés</TableHead>
                <TableHead className="w-10">
                  <span className="sr-only">Műveletek</span>
                </TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {list.loading && !list.data ? (
                <SkeletonRows cols={COLS} rows={3} />
              ) : list.error && !list.data ? (
                <ErrorRow cols={COLS} message={errorMessage(list.error)} onRetry={list.reload} />
              ) : list.data?.data.length === 0 ? (
                <EmptyRow cols={COLS} icon={UserRound} title="Nincs találat" hint="Próbálj más keresőszót." />
              ) : (
                list.data?.data.map((u) => (
                  <TableRow key={u.id} className={cn(!u.is_active && "text-muted-foreground")}>
                    <TableCell>
                      <span className="block font-medium">
                        {u.full_name}
                        {u.id === me?.id && <span className="ml-2 text-xs font-normal text-muted-foreground">(te)</span>}
                      </span>
                      <span className="text-xs text-muted-foreground">{u.email}</span>
                    </TableCell>
                    <TableCell>
                      <Badge variant={u.role === "admin" ? "default" : "secondary"}>{ROLE_LABELS[u.role]}</Badge>
                    </TableCell>
                    <TableCell>
                      {u.is_active ? <Badge variant="success">Aktív</Badge> : <Badge variant="outline">Letiltva</Badge>}
                    </TableCell>
                    <TableCell className="hidden text-sm md:table-cell">
                      {u.last_login_at ? formatDateTime(u.last_login_at) : "Még nem lépett be"}
                    </TableCell>
                    <TableCell>
                      <DropdownMenu>
                        <DropdownMenuTrigger asChild>
                          <Button variant="ghost" size="icon" className="size-8" aria-label={`${u.full_name} műveletek`}>
                            <MoreHorizontal />
                          </Button>
                        </DropdownMenuTrigger>
                        <DropdownMenuContent align="end">
                          <DropdownMenuItem onSelect={() => setEditing(u)}>Szerkesztés</DropdownMenuItem>
                          <DropdownMenuItem onSelect={() => setResetting(u)}>Új jelszó beállítása</DropdownMenuItem>
                          {u.id !== me?.id && (
                            <>
                              <DropdownMenuSeparator />
                              {u.is_active ? (
                                <DropdownMenuItem
                                  variant="destructive"
                                  onSelect={() =>
                                    setConfirm({
                                      title: "Felhasználó letiltása",
                                      description: `${u.full_name} nem tud többé belépni, és a nyitott munkamenetei azonnal megszűnnek. Az általa rögzített adatok megmaradnak.`,
                                      action: "Letiltás",
                                      destructive: true,
                                      onConfirm: () => setActive(u, false),
                                    })
                                  }
                                >
                                  Letiltás
                                </DropdownMenuItem>
                              ) : (
                                <DropdownMenuItem onSelect={() => setActive(u, true)}>Engedélyezés</DropdownMenuItem>
                              )}
                            </>
                          )}
                        </DropdownMenuContent>
                      </DropdownMenu>
                    </TableCell>
                  </TableRow>
                ))
              )}
            </TableBody>
          </Table>
        </div>
      </CardContent>

      <UserFormDialog
        user={editing}
        isSelf={editing !== "new" && editing?.id === me?.id}
        onClose={() => setEditing(null)}
        onSaved={() => {
          setEditing(null);
          refresh();
        }}
      />
      <ResetPasswordDialog user={resetting} onClose={() => setResetting(null)} />
      <ConfirmDialog options={confirm} onClose={() => setConfirm(null)} />
    </Card>
  );
}

function UserFormDialog({
  user,
  isSelf,
  onClose,
  onSaved,
}: {
  user: User | "new" | null;
  isSelf: boolean;
  onClose: () => void;
  onSaved: () => void;
}) {
  return (
    <Dialog open={user !== null} onOpenChange={(open) => !open && onClose()}>
      <DialogContent className="sm:max-w-md">
        {user !== null && (
          <UserForm key={user === "new" ? "new" : user.id} user={user === "new" ? null : user} isSelf={isSelf} onCancel={onClose} onSaved={onSaved} />
        )}
      </DialogContent>
    </Dialog>
  );
}

function UserForm({ user, isSelf, onCancel, onSaved }: { user: User | null; isSelf: boolean; onCancel: () => void; onSaved: () => void }) {
  const [email, setEmail] = useState(user?.email ?? "");
  const [name, setName] = useState(user?.full_name ?? "");
  const [role, setRole] = useState<Role>(user?.role ?? "staff");
  const [password, setPassword] = useState("");
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [saving, setSaving] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    setErrors({});
    try {
      if (user) {
        await api.patch(`/users/${user.id}`, { email, full_name: name, role });
        toast.success(role !== user.role ? "Mentve. A szerepkör-váltás miatt a felhasználónak újra be kell lépnie." : "Mentve.");
      } else {
        await api.post("/users", { email, full_name: name, role, password });
        toast.success(`${name} felhasználó létrehozva.`);
      }
      onSaved();
    } catch (err) {
      const fe = fieldErrors(err);
      setErrors(Object.keys(fe).length ? fe : { form: errorMessage(err) });
    } finally {
      setSaving(false);
    }
  }

  const err = (k: string) => errors[k] && <p className="text-xs text-destructive">{errors[k]}</p>;
  return (
    <form onSubmit={onSubmit} noValidate className="flex flex-col gap-5">
      <DialogHeader>
        <DialogTitle>{user ? "Felhasználó szerkesztése" : "Új felhasználó"}</DialogTitle>
        <DialogDescription>
          {user ? "A szerepkör módosítása kilépteti a felhasználót minden eszközön." : "A kezdő jelszót add át biztonságos csatornán."}
        </DialogDescription>
      </DialogHeader>
      <div className="flex flex-col gap-2">
        <Label htmlFor="user-name">Teljes név</Label>
        <Input id="user-name" value={name} onChange={(e) => setName(e.target.value)} aria-invalid={Boolean(errors.full_name) || undefined} />
        {err("full_name")}
      </div>
      <div className="flex flex-col gap-2">
        <Label htmlFor="user-email">E-mail</Label>
        <Input id="user-email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} aria-invalid={Boolean(errors.email) || undefined} />
        {err("email")}
      </div>
      <div className="flex flex-col gap-2">
        <Label htmlFor="user-role">Szerepkör</Label>
        <Select value={role} onValueChange={(v) => setRole(v as Role)} disabled={isSelf}>
          <SelectTrigger id="user-role" className="w-full">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            {(["admin", "staff", "viewer"] as Role[]).map((r) => (
              <SelectItem key={r} value={r}>
                {ROLE_LABELS[r]}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
        {isSelf && <p className="text-xs text-muted-foreground">A saját szerepkörödet csak egy másik admin módosíthatja.</p>}
      </div>
      {!user && (
        <div className="flex flex-col gap-2">
          <Label htmlFor="user-password">Kezdő jelszó</Label>
          <Input
            id="user-password"
            type="password"
            autoComplete="new-password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            aria-invalid={Boolean(errors.password) || undefined}
          />
          {err("password") ?? <p className="text-xs text-muted-foreground">Legalább 10 karakter.</p>}
        </div>
      )}
      {errors.form && (
        <p role="alert" className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">
          {errors.form}
        </p>
      )}
      <DialogFooter>
        <Button type="button" variant="outline" onClick={onCancel}>
          Mégse
        </Button>
        <Button type="submit" disabled={saving}>
          {saving && <Loader2 className="animate-spin" />} {user ? "Mentés" : "Létrehozás"}
        </Button>
      </DialogFooter>
    </form>
  );
}

function ResetPasswordDialog({ user, onClose }: { user: User | null; onClose: () => void }) {
  return (
    <Dialog open={user !== null} onOpenChange={(open) => !open && onClose()}>
      <DialogContent className="sm:max-w-md">{user && <ResetPasswordForm key={user.id} user={user} onDone={onClose} />}</DialogContent>
    </Dialog>
  );
}

function ResetPasswordForm({ user, onDone }: { user: User; onDone: () => void }) {
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    setError(null);
    try {
      await api.post(`/users/${user.id}/password`, { password });
      toast.success(`${user.full_name} új jelszava beállítva, a munkamenetei megszűntek.`);
      onDone();
    } catch (err) {
      setError(fieldErrors(err).password ?? errorMessage(err));
    } finally {
      setSaving(false);
    }
  }

  return (
    <form onSubmit={onSubmit} noValidate className="flex flex-col gap-5">
      <DialogHeader>
        <DialogTitle className="flex items-center gap-2">
          <KeyRound className="size-4" /> Új jelszó: {user.full_name}
        </DialogTitle>
        <DialogDescription>A felhasználó minden eszközön kilép, és az új jelszóval tud belépni.</DialogDescription>
      </DialogHeader>
      <div className="flex flex-col gap-2">
        <Label htmlFor="reset-password">Új jelszó</Label>
        <Input
          id="reset-password"
          type="password"
          autoComplete="new-password"
          value={password}
          onChange={(e) => setPassword(e.target.value)}
          aria-invalid={Boolean(error) || undefined}
        />
        {error ? <p className="text-xs text-destructive">{error}</p> : <p className="text-xs text-muted-foreground">Legalább 10 karakter.</p>}
      </div>
      <DialogFooter>
        <Button type="submit" disabled={saving || !password}>
          {saving && <Loader2 className="animate-spin" />} Beállítás
        </Button>
      </DialogFooter>
    </form>
  );
}
