import type { ApiErrorBody } from "@/types/api";

// Minden üzleti logika a Perl backendben van. Ez a kliens csak JSON-t továbbít a
// same-origin /api proxyn keresztül, és kezeli a CSRF-tokent.

const API_BASE = "/api/v1";
const SAFE_METHODS = new Set(["GET", "HEAD", "OPTIONS"]);

export class ApiError extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string,
    public details?: Record<string, string>,
  ) {
    super(message);
    this.name = "ApiError";
  }
}

export const SESSION_EXPIRED_EVENT = "stockflow:session-expired";

let csrfToken: string | null = null;

export function setCsrfToken(token: string | null) {
  csrfToken = token;
}

async function ensureCsrfToken(): Promise<string> {
  if (csrfToken) return csrfToken;
  const { csrf_token } = await request<{ csrf_token: string }>("GET", "/auth/csrf");
  csrfToken = csrf_token;
  return csrf_token;
}

async function request<T>(method: string, path: string, body?: unknown, retried = false): Promise<T> {
  const headers: Record<string, string> = { Accept: "application/json" };
  if (body !== undefined) headers["Content-Type"] = "application/json";
  if (!SAFE_METHODS.has(method)) headers["X-CSRF-Token"] = await ensureCsrfToken();

  const res = await fetch(`${API_BASE}${path}`, {
    method,
    headers,
    credentials: "same-origin",
    body: body === undefined ? undefined : JSON.stringify(body),
  });

  if (res.status === 204) return undefined as T;

  const data = await res.json().catch(() => null);
  if (!res.ok) {
    const err = (data as ApiErrorBody | null)?.error;
    // Lejárhatott a session, és vele együtt a token is: egyszer újrakérjük.
    if (err?.code === "csrf_failed" && !retried) {
      csrfToken = null;
      return request<T>(method, path, body, true);
    }
    // A session máshol véget ért (kijelentkezés, jelszócsere, inaktiválás):
    // szólunk az AuthProvidernek, hogy az alkalmazás visszatérjen a bejelentkezéshez.
    if (res.status === 401 && !path.startsWith("/auth/") && typeof window !== "undefined") {
      window.dispatchEvent(new Event(SESSION_EXPIRED_EVENT));
    }
    throw new ApiError(res.status, err?.code ?? "network_error", err?.message ?? res.statusText, err?.details);
  }
  return data as T;
}

export const api = {
  get: <T>(path: string) => request<T>("GET", path),
  post: <T>(path: string, body?: unknown) => request<T>("POST", path, body ?? {}),
  patch: <T>(path: string, body: unknown) => request<T>("PATCH", path, body),
  delete: <T>(path: string) => request<T>("DELETE", path),
};
