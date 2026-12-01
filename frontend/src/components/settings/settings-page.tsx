"use client";

import { useAuth } from "@/lib/auth";

import { AccountSettings } from "./account-settings";
import { UsersAdmin } from "./users-admin";

export function SettingsPage() {
  const { user } = useAuth();
  return (
    <div className="flex flex-col gap-6">
      <AccountSettings />
      {user?.role === "admin" && <UsersAdmin />}
    </div>
  );
}
