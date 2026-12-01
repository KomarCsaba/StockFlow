"use client";

import { useCallback, useEffect, useState } from "react";

import { api } from "@/lib/api/client";

interface Result<T> {
  key: string;
  data: T | null;
  error: unknown;
}

/**
 * Minimal data hook: GETs `path` (skips when null), exposes loading/error and
 * a reload(). The previous data stays visible while a new request runs, and
 * responses for an outdated path are ignored.
 */
export function useApi<T>(path: string | null) {
  const [tick, setTick] = useState(0);
  const [result, setResult] = useState<Result<T>>({ key: "", data: null, error: null });
  const key = path === null ? "" : `${path}#${tick}`;

  useEffect(() => {
    if (path === null) return;
    let cancelled = false;
    api
      .get<T>(path)
      .then((data) => !cancelled && setResult({ key, data, error: null }))
      .catch((error) => !cancelled && setResult((r) => ({ key, data: r.data, error })));
    return () => {
      cancelled = true;
    };
  }, [path, key]);

  const reload = useCallback(() => setTick((t) => t + 1), []);
  return {
    data: result.data,
    error: result.key === key ? result.error : null,
    loading: path !== null && result.key !== key,
    reload,
  };
}

export function useDebounced<T>(value: T, delay = 250): T {
  const [debounced, setDebounced] = useState(value);
  useEffect(() => {
    const t = setTimeout(() => setDebounced(value), delay);
    return () => clearTimeout(t);
  }, [value, delay]);
  return debounced;
}
