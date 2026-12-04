import "server-only";

import { absoluteUrl, getSiteUrl, PRODUCTION_SITE_URL } from "@/lib/site-config";

export const DEFAULT_INDEXNOW_KEY = "0e3afc3f3523412987b4a2ad51e2a052";
const INDEXNOW_ENDPOINT = "https://api.indexnow.org/indexnow";
const MAX_URLS_PER_BATCH = 10_000;

export type IndexNowResult = {
  ok: boolean;
  skipped?: boolean;
  status?: number;
  submittedCount: number;
  urls: string[];
  error?: string;
};

export function getIndexNowConfig() {
  const key = (process.env.INDEXNOW_KEY || DEFAULT_INDEXNOW_KEY).trim();
  const baseUrl = getSiteUrl() || PRODUCTION_SITE_URL;
  const host = new URL(baseUrl).hostname;
  const keyLocation = `${baseUrl}/${key}.txt`;
  return { key, host, keyLocation, baseUrl };
}

function normalizeUrlList(pathsOrUrls: string[], host: string): string[] {
  const unique = new Set<string>();
  for (const item of pathsOrUrls) {
    const trimmed = item.trim();
    if (!trimmed) continue;
    const resolved = absoluteUrl(trimmed);
    try {
      const parsed = new URL(resolved);
      if (parsed.hostname === host && (parsed.protocol === "https:" || parsed.protocol === "http:")) {
        unique.add(parsed.href);
      }
    } catch {
      // Ignore malformed URLs
    }
  }
  return [...unique];
}

/**
 * Notifies IndexNow (Bing, Yandex, Seznam, Naver) about created, updated, or deleted URLs.
 * Never throws so callers (admin save/publish actions) are not disrupted if IndexNow is unreachable.
 */
export async function notifyIndexNow(
  pathsOrUrls: string[],
  options: { force?: boolean; timeoutMs?: number } = {}
): Promise<IndexNowResult> {
  const { key, host, keyLocation } = getIndexNowConfig();
  const urls = normalizeUrlList(pathsOrUrls, host);

  if (!key || urls.length === 0) {
    return { ok: true, skipped: true, submittedCount: 0, urls: [] };
  }

  if (!options.force && process.env.NODE_ENV !== "production") {
    return { ok: true, skipped: true, submittedCount: 0, urls };
  }

  const timeoutMs = options.timeoutMs ?? 3500;
  let lastStatus: number | undefined;
  let submittedCount = 0;

  try {
    for (let i = 0; i < urls.length; i += MAX_URLS_PER_BATCH) {
      const batch = urls.slice(i, i + MAX_URLS_PER_BATCH);
      const response = await fetch(INDEXNOW_ENDPOINT, {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          host,
          key,
          keyLocation,
          urlList: batch,
        }),
        signal: AbortSignal.timeout(timeoutMs),
      });

      lastStatus = response.status;
      if (!response.ok) {
        const body = await response.text().catch(() => "");
        return {
          ok: false,
          status: response.status,
          submittedCount,
          urls,
          error: body || `IndexNow responded with HTTP ${response.status}`,
        };
      }

      submittedCount += batch.length;
    }

    return { ok: true, status: lastStatus, submittedCount, urls };
  } catch (err) {
    return {
      ok: false,
      status: lastStatus,
      submittedCount,
      urls,
      error: err instanceof Error ? err.message : "IndexNow request failed",
    };
  }
}
