import type { Metadata } from "next";

import { LoginForm } from "@/components/auth/login-form";
import { Logo } from "@/components/layout/logo";

export const metadata: Metadata = { title: "Bejelentkezés" };

export default function LoginPage() {
  return (
    <div className="flex min-h-screen flex-col items-center justify-center gap-8 bg-gradient-to-b from-primary/5 to-background p-4">
      <Logo />
      <LoginForm />
      <p className="max-w-sm text-center text-xs text-muted-foreground">
        Demó belépés: <span className="font-mono">admin@stockflow.local</span> /{" "}
        <span className="font-mono">demo1234</span>
      </p>
    </div>
  );
}
