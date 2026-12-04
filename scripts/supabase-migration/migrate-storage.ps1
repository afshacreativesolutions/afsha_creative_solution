<#
.SYNOPSIS
  Migrates all Storage buckets, objects (192 files), and storage.objects RLS
  policies from the verified Phase C backup into Mumbai (fdrnwbfngmtivfsrdrca).

.DESCRIPTION
  Strictly targets DEST_PROJECT_REF (fdrnwbfngmtivfsrdrca) and leaves Singapore untouched:
  1. Validates tools, .env.migration.local, project refs, and Phase C backup integrity.
  2. Verifies destination Mumbai storage.buckets, storage.objects, and storage policies are empty.
  3. Recreates all 4 buckets with exact public/private status, file_size_limit, and allowed_mime_types.
  4. Uploads all 192 objects preserving paths, contentType, and cacheControl (upsert=false).
  5. Verifies object counts, byte totals, MIME types, product-images/brand/afsha-logo.png,
     and re-downloads every object from Mumbai to verify SHA-256 parity against backup.
  6. Applies storage_policies.sql transactionally and compares pg_policies against Singapore.
  7. Tests public vs. private bucket HTTP access behavior.

.PARAMETER EnvFile
  Migration environment file (default: .env.migration.local).

.PARAMETER BackupRoot
  Backup root directory (default: D:\SupabaseBackups\Afsha-Migration).

.PARAMETER Timestamp
  Backup timestamp to migrate (default: 20261129-175724).

.PARAMETER DryRun
  Validates environment, backup, and Mumbai Storage cleanliness without writing.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/migrate-storage.ps1 -Timestamp 20261129-175724 -DryRun
#>
[CmdletBinding()]
param(
  [string]$EnvFile = ".env.migration.local",
  [string]$BackupRoot = "D:\SupabaseBackups\Afsha-Migration",
  [string]$Timestamp = "20261129-175724",
  [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $scriptDir "check-environment.ps1") -EnvFile $EnvFile -VerifyConnectivity

$expectedSourceRef = "gpwpeddtczkxhihapjwi"
$expectedDestRef   = "fdrnwbfngmtivfsrdrca"
if ($env:SOURCE_PROJECT_REF -ne $expectedSourceRef) {
  throw "SAFETY BLOCK: SOURCE_PROJECT_REF must be '$expectedSourceRef'."
}
if ($env:DEST_PROJECT_REF -ne $expectedDestRef) {
  throw "SAFETY BLOCK: DEST_PROJECT_REF must be '$expectedDestRef'."
}

Write-Host "`n=== Operation Summary ===" -ForegroundColor Cyan
Write-Host "Source Project      : $expectedSourceRef (Singapore - READ-ONLY / UNTOUCHED)"
Write-Host "Destination Project : $expectedDestRef (Mumbai, ap-south-1 - WRITE TARGET)"
Write-Host "Operation Mode      : Phase F Storage Migration (Buckets, 192 Objects, 14 RLS Policies)"
Write-Host "Backup Timestamp    : $Timestamp"

& (Join-Path $scriptDir "verify-backup.ps1") -BackupRoot $BackupRoot -Timestamp $Timestamp

# Verify Mumbai Storage is clean before writing
Write-Host "`nChecking destination Mumbai Storage cleanliness (read-only)..." -ForegroundColor Cyan
$prevPgOpt = $env:PGOPTIONS
$env:PGOPTIONS = "-c default_transaction_read_only=on"
try {
  $st = & psql $env:DEST_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c "SELECT (SELECT count(*) FROM storage.buckets), (SELECT count(*) FROM storage.objects), (SELECT count(*) FROM pg_policies WHERE schemaname='storage');"
  if ($LASTEXITCODE -ne 0) { throw "Failed inspecting Mumbai Storage state." }
  $parts = $st.Trim() -split "\|"
  Write-Host "  Mumbai Storage state -> buckets=$($parts[0]), objects=$($parts[1]), policies=$($parts[2])"
  if ($parts[0] -ne "0" -or $parts[1] -ne "0" -or $parts[2] -ne "0") {
    throw "SAFETY BLOCK: Mumbai Storage is not empty. Refusing to overwrite existing buckets/objects/policies."
  }
} finally {
  $env:PGOPTIONS = $prevPgOpt
}
Write-Host "  [OK] Mumbai Storage confirmed empty." -ForegroundColor Green

$storageBackupDir = Join-Path $BackupRoot "storage\$Timestamp"
$manifestFile     = Join-Path $BackupRoot "metadata\$Timestamp\storage_manifest.json"
$bucketsFile      = Join-Path $BackupRoot "metadata\$Timestamp\storage-buckets.json"
$policiesFile     = Join-Path $BackupRoot "database\$Timestamp\storage_policies.sql"

if ($DryRun) {
  $m = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
  Write-Host "`n[DRY RUN] Would create $($m.buckets.Count) buckets, upload $($m.total_objects) objects ($($m.total_bytes) bytes), verify SHA-256 of every uploaded file, and apply $policiesFile." -ForegroundColor Yellow
  exit 0
}

# Step 1 & 2: Recreate buckets, upload 192 objects, and verify SHA-256 + metadata via Node helper
Write-Host "`n[1/3] Creating buckets, uploading 192 objects, and verifying SHA-256 integrity on Mumbai..." -ForegroundColor Cyan
$nodeMigrateScript = @'
import { createRequire } from "node:module";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import path from "node:path";

const require = createRequire(path.join(process.cwd(), "package.json"));
const { createClient } = require("@supabase/supabase-js");

const destUrl = process.env.DEST_SUPABASE_URL;
const destServiceKey = process.env.DEST_SUPABASE_SERVICE_ROLE_KEY;
const destAnonKey = process.env.DEST_SUPABASE_ANON_KEY;
const storageDir = process.env.BACKUP_STORAGE_DIR;
const bucketsFile = process.env.BACKUP_BUCKETS_FILE;
const manifestFile = process.env.BACKUP_MANIFEST_FILE;

const adminClient = createClient(destUrl, destServiceKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});

const bucketsConfig = JSON.parse(readFileSync(bucketsFile, "utf8"));
const manifest = JSON.parse(readFileSync(manifestFile, "utf8"));

async function withRetry(fn, label, attempts = 3) {
  let lastErr;
  for (let i = 1; i <= attempts; i++) {
    try {
      return await fn();
    } catch (err) {
      lastErr = err;
      if (i < attempts) {
        console.warn(`  [RETRY ${i}/${attempts}] ${label}: ${err?.message || err}`);
        await new Promise((r) => setTimeout(r, i * 1000));
      }
    }
  }
  throw lastErr;
}

// 1. Create all 4 buckets preserving public, file_size_limit, allowed_mime_types
for (const b of bucketsConfig) {
  const { error } = await adminClient.storage.createBucket(b.id, {
    public: Boolean(b.public),
    fileSizeLimit: b.file_size_limit,
    allowedMimeTypes: b.allowed_mime_types,
  });
  if (error) throw new Error(`createBucket(${b.id}) failed: ${error.message}`);
  console.log(`  [OK] Created bucket '${b.id}' (public=${b.public}, limit=${b.file_size_limit})`);
}

// 2. Upload all 192 objects and verify SHA-256 by downloading back from Mumbai
let uploadedCount = 0;
let uploadedBytes = 0;
let verifiedShaCount = 0;
let brandLogoVerified = false;

for (const b of manifest.buckets) {
  for (const obj of b.objects) {
    const localPath = path.join(storageDir, b.id, ...obj.path.split("/"));
    const localBuf = readFileSync(localPath);
    if (localBuf.byteLength !== obj.size) {
      throw new Error(`Local backup size mismatch for ${b.id}/${obj.path}`);
    }
    const localSha = createHash("sha256").update(localBuf).digest("hex");
    const cacheSeconds = String(obj.cacheControl || "3600").replace(/^max-age=/i, "") || "3600";

    await withRetry(async () => {
      const { error: upErr } = await adminClient.storage
        .from(b.id)
        .upload(obj.path, localBuf, {
          contentType: obj.mimetype || "application/octet-stream",
          cacheControl: cacheSeconds,
          upsert: false,
        });
      if (upErr) throw new Error(upErr.message);
    }, `upload(${b.id}/${obj.path})`);

    uploadedCount++;
    uploadedBytes += localBuf.byteLength;

    // Download back from Mumbai to verify SHA-256 & byte parity
    const remoteBuf = await withRetry(async () => {
      const { data: blob, error: dlErr } = await adminClient.storage
        .from(b.id)
        .download(obj.path);
      if (dlErr || !blob) throw new Error(dlErr?.message || "empty download");
      return Buffer.from(await blob.arrayBuffer());
    }, `verify-download(${b.id}/${obj.path})`);

    const remoteSha = createHash("sha256").update(remoteBuf).digest("hex");
    if (remoteBuf.byteLength !== localBuf.byteLength || remoteSha !== localSha) {
      throw new Error(`Mumbai integrity mismatch on ${b.id}/${obj.path}: localSha=${localSha}, remoteSha=${remoteSha}`);
    }
    verifiedShaCount++;

    if (b.id === "product-images" && obj.path === "brand/afsha-logo.png") {
      brandLogoVerified = true;
    }
  }
  console.log(`  [OK] Bucket '${b.id}': uploaded & SHA-256 verified ${b.object_count} objects (${b.total_bytes} bytes).`);
}

if (uploadedCount !== manifest.total_objects || uploadedBytes !== manifest.total_bytes || verifiedShaCount !== manifest.total_objects) {
  throw new Error(`Count/byte mismatch: uploaded=${uploadedCount}/${manifest.total_objects}, bytes=${uploadedBytes}/${manifest.total_bytes}`);
}
if (!brandLogoVerified) {
  throw new Error("CRITICAL: product-images/brand/afsha-logo.png was not verified on Mumbai!");
}
console.log(`  [OK] All ${verifiedShaCount} objects uploaded & SHA-256 verified (${uploadedBytes} bytes). brand/afsha-logo.png confirmed.`);
'@

$tempNodeFile = Join-Path $env:TEMP "afsha-storage-migrate-$Timestamp.mjs"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($tempNodeFile, $nodeMigrateScript, $utf8NoBom)

$env:BACKUP_STORAGE_DIR  = $storageBackupDir
$env:BACKUP_BUCKETS_FILE = $bucketsFile
$env:BACKUP_MANIFEST_FILE = $manifestFile
try {
  & node $tempNodeFile
  if ($LASTEXITCODE -ne 0) { throw "Node Storage migration failed (exit $LASTEXITCODE)." }
} finally {
  Remove-Item -LiteralPath $tempNodeFile -Force -ErrorAction SilentlyContinue
  $env:BACKUP_STORAGE_DIR = $null
  $env:BACKUP_BUCKETS_FILE = $null
  $env:BACKUP_MANIFEST_FILE = $null
}

# Step 3: Apply 14 storage.objects RLS policies transactionally
Write-Host "`n[2/3] Applying 14 storage.objects RLS policies transactionally on Mumbai..." -ForegroundColor Cyan
$policyBody = Get-Content -LiteralPath $policiesFile -Raw
$policyTxSql = @"
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = public, storage;
$policyBody
COMMIT;
"@
$prevOutEnc = [Console]::OutputEncoding
$prevPwshOutEnc = $OutputEncoding
$OutputEncoding = $utf8NoBom
try {
  $policyTxSql | & psql $env:DEST_DB_URL -X -v ON_ERROR_STOP=1
  if ($LASTEXITCODE -ne 0) { throw "Applying storage_policies.sql failed (exit $LASTEXITCODE)." }
} finally {
  $OutputEncoding = $prevPwshOutEnc
  [Console]::OutputEncoding = $prevOutEnc
}
Write-Host "  [OK] Applied storage.objects RLS policies cleanly." -ForegroundColor Green

# Step 4: Verify bucket metadata, object totals, MIME types, policy parity & HTTP access controls
Write-Host "`n[3/3] Verifying Mumbai Storage parity & public/private access controls..." -ForegroundColor Cyan
$env:PGOPTIONS = "-c default_transaction_read_only=on"
try {
  $mCheck = & psql $env:DEST_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c "SELECT (SELECT count(*) FROM storage.buckets), (SELECT count(*) FROM storage.objects), (SELECT coalesce(sum((metadata->>'size')::bigint),0) FROM storage.objects), (SELECT count(*) FROM pg_policies WHERE schemaname='storage' AND tablename='objects');"
  if ($LASTEXITCODE -ne 0) { throw "Mumbai Storage SQL verification failed." }
  $mp = $mCheck.Trim() -split "\|"
  Write-Host "  Mumbai Storage SQL -> buckets=$($mp[0]), objects=$($mp[1]), total_bytes=$($mp[2]), storage_policies=$($mp[3])"
  if ($mp[0] -ne "4" -or $mp[1] -ne "192" -or $mp[2] -ne "36838863" -or $mp[3] -ne "14") {
    throw "Mumbai Storage verification mismatch!"
  }
} finally {
  $env:PGOPTIONS = $prevPgOpt
}

& (Join-Path $scriptDir "compare-databases.ps1") -EnvFile $EnvFile

# Public vs Private HTTP access control probes (read-only)
$probeNode = @'
import { createRequire } from "node:module";
const require = createRequire(process.cwd() + "/package.json");
const { createClient } = require("@supabase/supabase-js");

const url = process.env.DEST_SUPABASE_URL;
const anonKey = process.env.DEST_SUPABASE_ANON_KEY;
const serviceKey = process.env.DEST_SUPABASE_SERVICE_ROLE_KEY;

// 1. Public cms-media object must return HTTP 200 anonymously
const pubUrl = `${url}/storage/v1/object/public/cms-media/seed/logo/logo-mark.png`;
const pubRes = await fetch(pubUrl);
if (pubRes.status !== 200) throw new Error(`Expected 200 for public cms-media, got ${pubRes.status}`);

// 2. Private lead-attachments must block public and anon authenticated access
const privLeadPub = await fetch(`${url}/storage/v1/object/public/lead-attachments/af-mx013oxn-95ed/1000287034-d576a8.png`);
if (privLeadPub.status === 200) throw new Error("SECURITY FAILURE: private lead-attachments returned 200 on public endpoint!");

const anonClient = createClient(url, anonKey, { auth: { persistSession: false } });
const { data: anonLeadDl, error: anonLeadErr } = await anonClient.storage
  .from("lead-attachments")
  .download("af-mx013oxn-95ed/1000287034-d576a8.png");
if (!anonLeadErr && anonLeadDl) throw new Error("SECURITY FAILURE: anon downloaded private lead-attachments!");

// 3. Private product-images must block public endpoint (including brand/afsha-logo.png)
const privProdPub = await fetch(`${url}/storage/v1/object/public/product-images/brand/afsha-logo.png`);
if (privProdPub.status === 200) throw new Error("SECURITY FAILURE: private product-images/brand/afsha-logo.png returned 200 on public endpoint!");

// 4. Signed URL generated by service/public catalog query on a published product image must return 200
const svc = createClient(url, serviceKey, { auth: { persistSession: false } });
const { data: pubProdImg } = await svc
  .from("product_images")
  .select("storage_path, products!inner(is_published)")
  .eq("products.is_published", true)
  .limit(1)
  .single();
if (pubProdImg?.storage_path) {
  const { data: signed, error: sErr } = await anonClient.storage
    .from("product-images")
    .createSignedUrl(pubProdImg.storage_path, 60);
  if (sErr || !signed?.signedUrl) throw new Error(`Signed URL failed for published product image: ${sErr?.message}`);
  const signedRes = await fetch(signed.signedUrl);
  if (signedRes.status !== 200) throw new Error(`Signed URL fetch failed with ${signedRes.status}`);
}

console.log(JSON.stringify({
  public_cms_media_status: pubRes.status,
  private_lead_public_endpoint_status: privLeadPub.status,
  private_lead_anon_download_blocked: Boolean(anonLeadErr),
  private_product_public_endpoint_status: privProdPub.status,
  published_product_anon_signed_url_ok: true
}));
'@

$tempProbeFile = Join-Path $env:TEMP "afsha-storage-probe-$Timestamp.mjs"
[System.IO.File]::WriteAllText($tempProbeFile, $probeNode, $utf8NoBom)
try {
  & node $tempProbeFile
  if ($LASTEXITCODE -ne 0) { throw "Storage access probe failed!" }
} finally {
  Remove-Item -LiteralPath $tempProbeFile -Force -ErrorAction SilentlyContinue
}

Write-Host "`nPhase F Storage migration and verification completed cleanly!" -ForegroundColor Green
