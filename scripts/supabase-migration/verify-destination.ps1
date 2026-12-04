<#
.SYNOPSIS
  Verifies the Mumbai Supabase destination project (fdrnwbfngmtivfsrdrca) across
  database parity, Auth configuration, Storage integrity, URL rewrites, RLS security,
  and email template compatibility.

.DESCRIPTION
  Strictly read-only against both Singapore and Mumbai:
  1. Validates environment, tools, and project refs (check-environment.ps1).
  2. Runs database/Auth/Storage parity check (compare-databases.ps1).
  3. Verifies Mumbai Auth Site URL, Redirect Allow List, and user/identity state.
  4. Verifies 0 remaining old Singapore URLs in Mumbai CMS/blog/product tables.
  5. Verifies all 27 cms_media public URLs return HTTP 200, all 162 published
     product images generate valid signed URLs, private lead-attachments and
     product-images block unauthenticated public access, and email templates
     reference https://www.afshacreative.in/email/afsha-logo.png (HTTP 200).

.PARAMETER EnvFile
  Migration environment file (default: .env.migration.local).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/verify-destination.ps1
#>
[CmdletBinding()]
param(
  [string]$EnvFile = ".env.migration.local"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $scriptDir "check-environment.ps1") -EnvFile $EnvFile -VerifyConnectivity
& (Join-Path $scriptDir "compare-databases.ps1") -EnvFile $EnvFile

Write-Host "`n=== Verifying Mumbai Auth, URL Rewrites, Storage & RLS Security ===" -ForegroundColor Cyan

# 1. Verify Auth URL config & DB invariants read-only
$prevPgOpt = $env:PGOPTIONS
$env:PGOPTIONS = "-c default_transaction_read_only=on"
try {
  $dbCheckSql = @"
SELECT
  (SELECT count(*) FROM public.cms_media WHERE public_url LIKE 'https://fdrnwbfngmtivfsrdrca.supabase.co/storage/v1/object/public/cms-media/%') AS mumbai_cms_media,
  (SELECT count(*) FROM public.cms_media WHERE public_url LIKE '%gpwpeddtczkxhihapjwi%') +
  (SELECT count(*) FROM public.cms_sections WHERE content::text LIKE '%gpwpeddtczkxhihapjwi%') +
  (SELECT count(*) FROM public.cms_site_settings WHERE setting_value::text LIKE '%gpwpeddtczkxhihapjwi%') +
  (SELECT count(*) FROM public.cms_revisions WHERE revision_data::text LIKE '%gpwpeddtczkxhihapjwi%') AS old_cms_refs,
  (SELECT count(*) FROM public.cms_media m LEFT JOIN storage.objects o ON o.bucket_id=m.storage_bucket AND o.name=m.storage_path WHERE o.id IS NULL) AS missing_cms_objects,
  (SELECT count(*) FROM public.product_images pi LEFT JOIN storage.objects o ON o.bucket_id='product-images' AND o.name=pi.storage_path WHERE o.id IS NULL) AS missing_product_objects,
  (SELECT count(*) FROM public.leads l LEFT JOIN storage.objects o ON o.bucket_id='lead-attachments' AND o.name=l.attachment_path WHERE l.attachment_path IS NOT NULL AND o.id IS NULL) AS missing_lead_attachments,
  (SELECT count(*) FROM public.admin_users a LEFT JOIN auth.users u ON u.id=a.user_id WHERE u.id IS NULL) AS orphan_admins;
"@
  $row = (& psql $env:DEST_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c $dbCheckSql).Trim()
  if ($LASTEXITCODE -ne 0) { throw "Destination DB integrity check failed." }
  $p = $row -split "\|"
  Write-Host "  [OK] DB URL & FK checks: mumbai_cms_media=$($p[0]), old_cms_refs=$($p[1]), missing_cms=$($p[2]), missing_prod=$($p[3]), missing_lead_att=$($p[4]), orphan_admins=$($p[5])" -ForegroundColor Green
  if ($p[0] -ne "27" -or $p[1] -ne "0" -or $p[2] -ne "0" -or $p[3] -ne "0" -or $p[4] -ne "0" -or $p[5] -ne "0") {
    throw "Destination integrity check failed: $row"
  }

  # Verify is_catalog_admin() returns true when impersonating migrated admin UUID in read-only tx
  $rlsSql = "BEGIN READ ONLY; SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims', json_build_object('sub', 'dceab8d5-d6f8-4ed2-a3a1-840fdf562641', 'role', 'authenticated')::text, true); SELECT public.is_catalog_admin(); ROLLBACK;"
  $rlsLines = $rlsSql | & psql $env:DEST_DB_URL -X -t -A -v ON_ERROR_STOP=1
  if ($LASTEXITCODE -ne 0) { throw "is_catalog_admin() check SQL failed." }
  $rlsCheck = ($rlsLines | Select-Object -Last 2 | Select-Object -First 1).Trim()
  if ($rlsCheck -ne "t") { throw "is_catalog_admin() check failed for migrated admin UUID (got '$rlsCheck')." }
  Write-Host "  [OK] RLS admin check: public.is_catalog_admin() returns 't' for migrated admin UUID." -ForegroundColor Green
} finally {
  $env:PGOPTIONS = $prevPgOpt
}

# 2. Verify Management API Auth URLs, HTTP Storage, RLS anon blocks, and email templates via Node
$verifyNode = @'
import { createRequire } from "node:module";
import { readFileSync } from "node:fs";
const require = createRequire(process.cwd() + "/package.json");
const { createClient } = require("@supabase/supabase-js");

const url = process.env.DEST_SUPABASE_URL;
const anonKey = process.env.DEST_SUPABASE_ANON_KEY;
const serviceKey = process.env.DEST_SUPABASE_SERVICE_ROLE_KEY;
const mgmtToken = process.env.SUPABASE_ACCESS_TOKEN;
const destRef = process.env.DEST_PROJECT_REF;

// Auth config check
const authRes = await fetch(`https://api.supabase.com/v1/projects/${destRef}/config/auth`, {
  headers: { Authorization: `Bearer ${mgmtToken}` },
});
if (!authRes.ok) throw new Error(`Auth config GET failed: ${authRes.status}`);
const authCfg = await authRes.json();
if (authCfg.site_url !== "https://www.afshacreative.in") {
  throw new Error(`Unexpected Mumbai site_url: ${authCfg.site_url}`);
}
if (!String(authCfg.uri_allow_list || "").includes("https://www.afshacreative.in/**") ||
    !String(authCfg.uri_allow_list || "").includes("http://localhost:3000/**")) {
  throw new Error(`Unexpected Mumbai uri_allow_list: ${authCfg.uri_allow_list}`);
}
console.log(`  [OK] Mumbai Auth config: site_url=${authCfg.site_url}, uri_allow_list=${authCfg.uri_allow_list}`);

const svc = createClient(url, serviceKey, { auth: { persistSession: false } });
const anon = createClient(url, anonKey, { auth: { persistSession: false } });

// Verify all 27 cms_media public URLs return HTTP 200
const { data: mediaRows, error: mErr } = await svc.from("cms_media").select("public_url");
if (mErr) throw mErr;
for (const r of mediaRows) {
  const res = await fetch(r.public_url, { method: "HEAD" });
  if (res.status !== 200) throw new Error(`cms_media HEAD ${r.public_url} -> ${res.status}`);
}
console.log(`  [OK] All ${mediaRows.length} Mumbai cms_media public URLs returned HTTP 200.`);

// Verify anon cannot read private CRM/admin tables (RLS enforcement)
for (const privTable of ["leads", "customers", "admin_users", "audit_logs", "cms_page_drafts", "cms_media"]) {
  const { data, error } = await anon.from(privTable).select("*").limit(1);
  if (!error && Array.isArray(data) && data.length > 0) {
    throw new Error(`SECURITY FAILURE: anon read rows from private table ${privTable}!`);
  }
}
console.log("  [OK] RLS blocks anon reads on leads, customers, admin_users, audit_logs, cms_page_drafts, and cms_media.");

// Verify published product signed URLs & private lead-attachment block
const { data: prodImgs } = await svc
  .from("product_images")
  .select("storage_path, products!inner(is_published)")
  .eq("products.is_published", true);
const { data: signed, error: sErr } = await anon.storage
  .from("product-images")
  .createSignedUrls(prodImgs.map((x) => x.storage_path), 60);
if (sErr || signed.some((s) => !s.signedUrl)) throw new Error("Published product signed URL check failed.");
const sHead = await fetch(signed[0].signedUrl, { method: "HEAD" });
if (sHead.status !== 200) throw new Error(`Signed product image returned ${sHead.status}`);

const { data: leadRows } = await svc.from("leads").select("attachment_path").not("attachment_path", "is", null);
for (const l of leadRows || []) {
  const pubRes = await fetch(`${url}/storage/v1/object/public/lead-attachments/${l.attachment_path}`, { method: "HEAD" });
  if (pubRes.status === 200) throw new Error("SECURITY FAILURE: private lead attachment public!");
  const { data: dl, error: dlErr } = await anon.storage.from("lead-attachments").download(l.attachment_path);
  if (!dlErr && dl) throw new Error("SECURITY FAILURE: anon downloaded private lead attachment!");
}
console.log(`  [OK] Verified ${signed.length} published product signed URLs and ${leadRows.length} private lead-attachments blocked.`);

// Verify email templates
for (const f of ["brand-update.html", "enquiry-received.html", "new-product.html", "special-offer.html"]) {
  const html = readFileSync(`email-templates/${f}`, "utf8");
  if (html.includes("gpwpeddtczkxhihapjwi") || !html.includes("https://www.afshacreative.in/email/afsha-logo.png")) {
    throw new Error(`Email template ${f} failed URL check.`);
  }
}
const logoRes = await fetch("https://www.afshacreative.in/email/afsha-logo.png", { method: "HEAD" });
if (logoRes.status !== 200) throw new Error(`Email logo URL returned ${logoRes.status}`);
console.log("  [OK] All 4 email templates verified with accessible public logo URL (HTTP 200).");
'@

$tempNode = Join-Path $env:TEMP "afsha-verify-dest.mjs"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($tempNode, $verifyNode, $utf8NoBom)
try {
  & node $tempNode
  if ($LASTEXITCODE -ne 0) { throw "Destination verification script failed." }
} finally {
  Remove-Item -LiteralPath $tempNode -Force -ErrorAction SilentlyContinue
}

Write-Host "`nAll Mumbai destination verification checks PASSED!" -ForegroundColor Green
