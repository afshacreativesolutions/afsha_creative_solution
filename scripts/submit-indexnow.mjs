// scripts/submit-indexnow.mjs
// Submits URLs from the live sitemap (or CLI arguments) to IndexNow.
// Usage:
//   npm run indexnow:submit
//   node scripts/submit-indexnow.mjs https://www.afshacreative.in/ https://www.afshacreative.in/products

const SITE_URL = (process.env.NEXT_PUBLIC_SITE_URL || "https://www.afshacreative.in").replace(/\/+$/, "");
const INDEXNOW_KEY = (process.env.INDEXNOW_KEY || "0e3afc3f3523412987b4a2ad51e2a052").trim();
const INDEXNOW_ENDPOINT = "https://api.indexnow.org/indexnow";

async function collectSitemapUrls() {
  const res = await fetch(`${SITE_URL}/sitemap.xml`, { signal: AbortSignal.timeout(10000) });
  if (!res.ok) {
    throw new Error(`Failed to fetch ${SITE_URL}/sitemap.xml (HTTP ${res.status})`);
  }
  const xml = await res.text();
  return [...xml.matchAll(/<loc>([^<]+)<\/loc>/g)].map((m) => m[1].trim()).filter(Boolean);
}

async function main() {
  const cliUrls = process.argv.slice(2).map((u) => u.trim()).filter(Boolean);
  const urlList = cliUrls.length > 0 ? cliUrls : await collectSitemapUrls();

  if (urlList.length === 0) {
    console.error("No URLs found to submit.");
    process.exit(1);
  }

  const host = new URL(SITE_URL).hostname;
  const keyLocation = `${SITE_URL}/${INDEXNOW_KEY}.txt`;

  const keyRes = await fetch(keyLocation, { signal: AbortSignal.timeout(8000) });
  const keyText = keyRes.ok ? (await keyRes.text()).trim() : "";
  if (!keyRes.ok || keyText !== INDEXNOW_KEY) {
    console.error(
      `Key file check failed at ${keyLocation} (HTTP ${keyRes.status}). Deploy public/${INDEXNOW_KEY}.txt first before submitting to IndexNow.`
    );
    process.exit(1);
  }

  console.log(`Submitting ${urlList.length} URL(s) to IndexNow for ${host}...`);
  const res = await fetch(INDEXNOW_ENDPOINT, {
    method: "POST",
    headers: { "Content-Type": "application/json; charset=utf-8" },
    body: JSON.stringify({
      host,
      key: INDEXNOW_KEY,
      keyLocation,
      urlList,
    }),
    signal: AbortSignal.timeout(10000),
  });

  const body = await res.text().catch(() => "");
  if (!res.ok) {
    console.error(`IndexNow submission failed (HTTP ${res.status}): ${body}`);
    process.exit(1);
  }

  console.log(`IndexNow accepted ${urlList.length} URL(s) (HTTP ${res.status}).`);
}

main().catch((err) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
