"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";

import { api, ApiError, SESSION_EXPIRED_EVENT, setCsrfToken } from "@/lib/api/client";
import type { User } from "@/types/api";

interface AuthState {
  user: User | null;
  loading: boolean;
  login: (email: string, password: string) => Promise<User>;
  logout: () => Promise<void>;
  /** Miután a felhasználó módosította a saját profilját. */
  setUser: (user: User) => void;
}

const AuthContext = createContext<AuthState | null>(null);

// Maga a session egy, a Perl backend által kiadott HttpOnly cookie, amelyhez a
// JavaScript nem fér hozzá; a frontend csak azt kérdezi meg, „ki vagyok?”.
export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [user, setUser] = useState<User | null>(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    api
      .get<{ user: User }>("/auth/me")
      .then((res) => setUser(res.user))
      .catch((err) => {
        if (!(err instanceof ApiError && err.status === 401)) console.error(err);
        setUser(null);
      })
      .finally(() => setLoading(false));
  }, []);

  useEffect(() => {
    const expired = () => {
      setCsrfToken(null);
      setUser(null);
    };
    window.addEventListener(SESSION_EXPIRED_EVENT, expired);
    return () => window.removeEventListener(SESSION_EXPIRED_EVENT, expired);
  }, []);

  const login = useCallback(async (email: string, password: string) => {
    const res = await api.post<{ user: User; csrf_token: string }>("/auth/login", { email, password });
    setCsrfToken(res.csrf_token);
    setUser(res.user);
    return res.user;
  }, []);

  const logout = useCallback(async () => {
    await api.post("/auth/logout");
    setCsrfToken(null);
    setUser(null);
  }, []);

  const value = useMemo(() => ({ user, loading, login, logout, setUser }), [user, loading, login, logout]);
  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error("useAuth must be used inside <AuthProvider>");
  return ctx;
}

export const ROLE_LABELS: Record<User["role"], string> = {
  admin: "Adminisztrátor",
  staff: "Munkatárs",
  viewer: "Megtekintő",
};
