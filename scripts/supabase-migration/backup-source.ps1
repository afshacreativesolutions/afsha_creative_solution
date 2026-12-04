<#
.SYNOPSIS
  Creates a complete, verifiable, read-only backup of the Singapore Supabase
  source project (gpwpeddtczkxhihapjwi) under D:\SupabaseBackups\Afsha-Migration\.

.DESCRIPTION
  Read-only against Singapore (gpwpeddtczkxhihapjwi). Performs zero writes on
  source or destination projects:
  1. Dumps public schema, public data, and custom-format archive via pg_dump 17.12,
     filtering out the optional platform helper rls_auto_enable() into public_schema.sql
     while retaining public_schema_raw.sql and documenting the diff.
  2. Exports storage.objects RLS policies, extensions inventory, and live row counts.
  3. Exports auth.users + auth.identities (preserving UUIDs & password hashes, omitting
     generated columns) into AES-256-CBC + HMAC-SHA256 encrypted storage protected by
     Windows DPAPI (CurrentUser) without writing plaintext Auth records to disk.
  4. Downloads all Storage objects across all buckets with byte-size verification.
  5. Exports sanitized (secret-free) Management API configuration metadata.
  6. Generates SHA-256 checksums across all backup files.

.PARAMETER EnvFile
  Migration environment file path (default: .env.migration.local).

.PARAMETER BackupRoot
  Root backup directory outside Git (default: D:\SupabaseBackups\Afsha-Migration).

.PARAMETER Timestamp
  Backup timestamp folder name (default: yyyyMMdd-HHmmss).

.PARAMETER DryRun
  Validates environment and prints planned operations without writing backup files.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/backup-source.ps1
#>
[CmdletBinding()]
param(
  [string]$EnvFile = ".env.migration.local",
  [string]$BackupRoot = "D:\SupabaseBackups\Afsha-Migration",
  [string]$Timestamp = (Get-Date -Format "yyyyMMdd-HHmmss"),
  [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $scriptDir "check-environment.ps1") -EnvFile $EnvFile -VerifyConnectivity

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
function Write-Utf8NoBomLines {
  param([string]$Path, [string[]]$Lines)
  [System.IO.File]::WriteAllLines($Path, $Lines, $utf8NoBom)
}
function Write-Utf8NoBomText {
  param([string]$Path, [string]$Text)
  [System.IO.File]::WriteAllText($Path, $Text, $utf8NoBom)
}

$expectedSourceRef = "gpwpeddtczkxhihapjwi"
if ($env:SOURCE_PROJECT_REF -ne $expectedSourceRef) {
  throw "Refusing backup: SOURCE_PROJECT_REF must be '$expectedSourceRef'."
}

Write-Host "`n=== Operation Summary ===" -ForegroundColor Cyan
Write-Host "Source Project : $($env:SOURCE_PROJECT_REF) (Singapore, ap-southeast-1)"
Write-Host "Destination    : NONE (Phase C Backup Only — zero writes to Mumbai)"
Write-Host "Operation Mode : READ-ONLY source extraction -> local $BackupRoot"
Write-Host "Timestamp      : $Timestamp"

$dirs = @{
  Database  = Join-Path $BackupRoot "database\$Timestamp"
  Auth      = Join-Path $BackupRoot "auth\$Timestamp"
  Storage   = Join-Path $BackupRoot "storage\$Timestamp"
  Metadata  = Join-Path $BackupRoot "metadata\$Timestamp"
  Reports   = Join-Path $BackupRoot "reports\$Timestamp"
  Checksums = Join-Path $BackupRoot "checksums\$Timestamp"
}

if ($DryRun) {
  Write-Host "`n[DRY RUN] Would create directories and run pg_dump, encrypted Auth export, Storage download (192 objects), metadata export, and SHA-256 checksums." -ForegroundColor Yellow
  foreach ($k in $dirs.Keys) { Write-Host "  - $($dirs[$k])" }
  exit 0
}

foreach ($d in $dirs.Values) {
  New-Item -ItemType Directory -Force -Path $d | Out-Null
}

# 1. Database Backup (pg_dump 17.12, read-only)
Write-Host "`n[1/5] Backing up PostgreSQL public schema, data, RLS, grants, and policies..." -ForegroundColor Cyan
$rawSchemaFile   = Join-Path $dirs.Database "public_schema_raw.sql"
$cleanSchemaFile = Join-Path $dirs.Database "public_schema.sql"
$dataFile        = Join-Path $dirs.Database "public_data.sql"
$customDumpFile  = Join-Path $dirs.Database "public_full.dump"
$customListFile  = Join-Path $dirs.Database "public_full_filtered.list"
$storagePolFile  = Join-Path $dirs.Database "storage_policies.sql"
$filterNoteFile  = Join-Path $dirs.Reports  "schema-filter-notes.txt"

& pg_dump $env:SOURCE_DB_URL --schema=public --schema-only --no-owner --format=plain --file=$rawSchemaFile
if ($LASTEXITCODE -ne 0) { throw "pg_dump schema-only failed (exit $LASTEXITCODE)." }

& pg_dump $env:SOURCE_DB_URL --schema=public --data-only --no-owner --format=plain --file=$dataFile
if ($LASTEXITCODE -ne 0) { throw "pg_dump data-only failed (exit $LASTEXITCODE)." }

& pg_dump $env:SOURCE_DB_URL --schema=public --no-owner --format=custom --file=$customDumpFile
if ($LASTEXITCODE -ne 0) { throw "pg_dump custom archive failed (exit $LASTEXITCODE)." }

# Filter out optional platform helper rls_auto_enable() cleanly from public_schema.sql & pg_restore list
$rawLines = Get-Content -LiteralPath $rawSchemaFile
$cleanLines = New-Object System.Collections.Generic.List[string]
$removedLines = New-Object System.Collections.Generic.List[string]
$skipBlock = $false
foreach ($line in $rawLines) {
  if ($line -match '^CREATE FUNCTION public\.rls_auto_enable\(\)') {
    $skipBlock = $true
    $removedLines.Add($line)
    continue
  }
  if ($skipBlock) {
    $removedLines.Add($line)
    if ($line -match '^\s*(\$\$|\$_\$);') {
      $skipBlock = $false
    }
    continue
  }
  if ($line -match 'rls_auto_enable\(\)') {
    $removedLines.Add($line)
    continue
  }
  $cleanLines.Add($line)
}
Write-Utf8NoBomLines -Path $cleanSchemaFile -Lines $cleanLines
$noteLines = @(
  "Filtered optional Supabase platform function public.rls_auto_enable() from public_schema.sql ($($removedLines.Count) lines removed):",
  ""
) + $removedLines
Write-Utf8NoBomLines -Path $filterNoteFile -Lines $noteLines

$rawList = & pg_restore --list $customDumpFile
if ($LASTEXITCODE -ne 0) { throw "pg_restore --list failed (exit $LASTEXITCODE)." }
$filteredList = $rawList | Where-Object { $_ -notmatch "rls_auto_enable" }
Write-Utf8NoBomLines -Path $customListFile -Lines $filteredList

# Export storage.objects RLS policies (read-only)
$prevPgOpt = $env:PGOPTIONS
$env:PGOPTIONS = "-c default_transaction_read_only=on"
try {
  $polSql = @"
SELECT
  'DROP POLICY IF EXISTS ' || quote_ident(policyname) || ' ON ' || quote_ident(schemaname) || '.' || quote_ident(tablename) || ';' || E'\n' ||
  'CREATE POLICY ' || quote_ident(policyname) || ' ON ' || quote_ident(schemaname) || '.' || quote_ident(tablename) ||
  ' AS ' || permissive ||
  ' FOR ' || cmd ||
  ' TO ' || array_to_string(ARRAY(SELECT quote_ident(r) FROM unnest(roles) AS r), ', ') ||
  CASE WHEN qual IS NOT NULL THEN ' USING (' || qual || ')' ELSE '' END ||
  CASE WHEN with_check IS NOT NULL THEN ' WITH CHECK (' || with_check || ')' ELSE '' END ||
  ';'
FROM pg_policies
WHERE schemaname = 'storage' AND tablename = 'objects'
ORDER BY policyname;
"@
  $polStatements = & psql $env:SOURCE_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c $polSql
  if ($LASTEXITCODE -ne 0) { throw "Exporting storage.objects RLS policies failed." }
  Write-Utf8NoBomLines -Path $storagePolFile -Lines $polStatements

  # Export extensions and live table row counts
  $extJson = & psql $env:SOURCE_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c "SELECT json_agg(t) FROM (SELECT e.extname, e.extversion, n.nspname AS schema FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace ORDER BY 1) t;"
  if ($LASTEXITCODE -ne 0) { throw "Extensions query failed." }
  Write-Utf8NoBomText -Path (Join-Path $dirs.Metadata "extensions_inventory.json") -Text ($extJson -join "`n")

  $countSql = @"
SELECT json_object_agg(relname, row_count)
FROM (
  SELECT c.relname,
         (xpath('/row/cnt/text()', xml_count))[1]::text::int AS row_count
  FROM (
    SELECT relname,
           query_to_xml(format('SELECT count(*) AS cnt FROM %I.%I', nspname, relname), false, true, '') AS xml_count
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relkind = 'r'
  ) t
  JOIN pg_class c ON c.relname = t.relname
  JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = 'public'
  ORDER BY c.relname
) s;
"@
  $countsJson = & psql $env:SOURCE_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c $countSql
  if ($LASTEXITCODE -ne 0) { throw "Exact row count snapshot failed." }
  Write-Utf8NoBomText -Path (Join-Path $dirs.Metadata "table_row_counts.json") -Text ($countsJson -join "`n")
} finally {
  $env:PGOPTIONS = $prevPgOpt
}
Write-Host "  [OK] Database dumps and policy exports completed." -ForegroundColor Green

# 2. Encrypted Auth Export (AES-256-CBC + HMAC-SHA256 + Windows DPAPI CurrentUser)
Write-Host "`n[2/5] Exporting Auth users and identities (encrypted at rest, zero plaintext on disk)..." -ForegroundColor Cyan
$env:PGOPTIONS = "-c default_transaction_read_only=on"
$authJson = $null
try {
  $authExportSql = @"
SELECT json_build_object(
  'exported_at', now(),
  'source_project_ref', '$expectedSourceRef',
  'gotrue_latest_migration', (SELECT max(version) FROM auth.schema_migrations),
  'users', coalesce((
    SELECT json_agg(row_to_json(u))
    FROM (
      SELECT
        instance_id, id, aud, role, email, encrypted_password,
        email_confirmed_at, invited_at, confirmation_token, confirmation_sent_at,
        recovery_token, recovery_sent_at, email_change_token_new, email_change,
        email_change_sent_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
        is_super_admin, created_at, updated_at, phone, phone_confirmed_at,
        phone_change, phone_change_token, phone_change_sent_at,
        email_change_token_current, email_change_confirm_status, banned_until,
        reauthentication_token, reauthentication_sent_at, is_sso_user,
        deleted_at, is_anonymous
      FROM auth.users
      ORDER BY created_at ASC
    ) u
  ), '[]'::json),
  'identities', coalesce((
    SELECT json_agg(row_to_json(i))
    FROM (
      SELECT
        provider_id, user_id, identity_data, provider,
        last_sign_in_at, created_at, updated_at, id
      FROM auth.identities
      ORDER BY created_at ASC
    ) i
  ), '[]'::json)
)::text;
"@
  $authJson = (& psql $env:SOURCE_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c $authExportSql) -join ""
  if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($authJson)) {
    throw "Auth query export failed."
  }
} finally {
  $env:PGOPTIONS = $prevPgOpt
}

Add-Type -AssemblyName System.Security
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$keyBundle = New-Object byte[] 64 # 32 bytes AES-256 + 32 bytes HMAC-SHA256
$rng.GetBytes($keyBundle)
$aesKey  = $keyBundle[0..31]
$hmacKey = $keyBundle[32..63]

$aes = [System.Security.Cryptography.Aes]::Create()
$aes.KeySize = 256
$aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
$aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
$aes.Key = $aesKey
$aes.GenerateIV()
$iv = $aes.IV

$plainBytes = [System.Text.Encoding]::UTF8.GetBytes($authJson)
$encryptor = $aes.CreateEncryptor()
$cipherBytes = $encryptor.TransformFinalBlock($plainBytes, 0, $plainBytes.Length)
$encryptor.Dispose()
$aes.Dispose()

# Format: [16-byte IV][cipherBytes][32-byte HMAC-SHA256(IV + cipherBytes)]
$ivPlusCipher = New-Object byte[] ($iv.Length + $cipherBytes.Length)
[Buffer]::BlockCopy($iv, 0, $ivPlusCipher, 0, $iv.Length)
[Buffer]::BlockCopy($cipherBytes, 0, $ivPlusCipher, $iv.Length, $cipherBytes.Length)

$hmac = New-Object System.Security.Cryptography.HMACSHA256(,$hmacKey)
$tag = $hmac.ComputeHash($ivPlusCipher)
$hmac.Dispose()

$payload = New-Object byte[] ($ivPlusCipher.Length + $tag.Length)
[Buffer]::BlockCopy($ivPlusCipher, 0, $payload, 0, $ivPlusCipher.Length)
[Buffer]::BlockCopy($tag, 0, $payload, $ivPlusCipher.Length, $tag.Length)

$protectedKey = [System.Security.Cryptography.ProtectedData]::Protect(
  $keyBundle,
  $null,
  [System.Security.Cryptography.DataProtectionScope]::CurrentUser
)

$authEncPath = Join-Path $dirs.Auth "auth_export.enc"
$authKeyPath = Join-Path $dirs.Auth "auth_export.key.dpapi"
[System.IO.File]::WriteAllBytes($authEncPath, $payload)
[System.IO.File]::WriteAllBytes($authKeyPath, $protectedKey)

# Extract non-secret summary only, then clear plaintext from memory
$authParsed = $authJson | ConvertFrom-Json
$authSummary = [ordered]@{
  source_project_ref      = $expectedSourceRef
  gotrue_latest_migration = $authParsed.gotrue_latest_migration
  users_count             = @($authParsed.users).Count
  identities_count        = @($authParsed.identities).Count
  user_ids                = @($authParsed.users | ForEach-Object { $_.id })
  encryption              = "AES-256-CBC + HMAC-SHA256; key protected via Windows DPAPI CurrentUser"
  plaintext_on_disk       = $false
}
[Array]::Clear($plainBytes, 0, $plainBytes.Length)
[Array]::Clear($keyBundle, 0, $keyBundle.Length)
[Array]::Clear($aesKey, 0, $aesKey.Length)
[Array]::Clear($hmacKey, 0, $hmacKey.Length)
$authJson = $null
$authParsed = $null

Write-Utf8NoBomText -Path (Join-Path $dirs.Auth "auth_summary.json") -Text ($authSummary | ConvertTo-Json -Depth 5)
Write-Host "  [OK] Encrypted Auth backup written ($($authSummary.users_count) user, $($authSummary.identities_count) identity)." -ForegroundColor Green

# 3. Storage Download & Metadata Export via Node Helper
Write-Host "`n[3/5] Downloading all Storage buckets and objects + Management metadata..." -ForegroundColor Cyan
$nodeBackupScript = @'
import { createRequire } from "node:module";
import { mkdirSync, writeFileSync } from "node:fs";
import path from "node:path";

const require = createRequire(path.join(process.cwd(), "package.json"));
const { createClient } = require("@supabase/supabase-js");

const sourceUrl = process.env.SOURCE_SUPABASE_URL;
const sourceKey = process.env.SOURCE_SUPABASE_SERVICE_ROLE_KEY;
const mgmtToken = process.env.SUPABASE_ACCESS_TOKEN;
const sourceRef = process.env.SOURCE_PROJECT_REF;
const storageDir = process.env.BACKUP_STORAGE_DIR;
const metadataDir = process.env.BACKUP_METADATA_DIR;

const supabase = createClient(sourceUrl, sourceKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});

const { data: buckets, error: bErr } = await supabase.storage.listBuckets();
if (bErr) throw new Error(`listBuckets failed: ${bErr.message}`);

writeFileSync(path.join(metadataDir, "storage-buckets.json"), JSON.stringify(buckets, null, 2));

const manifest = { source_project_ref: sourceRef, buckets: [], total_objects: 0, total_bytes: 0 };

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

for (const b of buckets) {
  const bucketDir = path.join(storageDir, b.id);
  mkdirSync(bucketDir, { recursive: true });
  const objects = [];

  async function walk(prefix = "") {
    let offset = 0;
    while (true) {
      const { data: items, error: lErr } = await withRetry(
        () =>
          supabase.storage
            .from(b.id)
            .list(prefix, { limit: 100, offset, sortBy: { column: "name", order: "asc" } }),
        `list(${b.id}/${prefix})`
      );
      if (lErr) throw new Error(`list(${b.id}/${prefix}) failed: ${lErr.message}`);
      if (!items || items.length === 0) break;
      for (const item of items) {
        const fullPath = prefix ? `${prefix}/${item.name}` : item.name;
        if (item.id === null) {
          await walk(fullPath);
        } else {
          const buf = await withRetry(async () => {
            const { data: blob, error: dErr } = await supabase.storage.from(b.id).download(fullPath);
            if (dErr || !blob) throw new Error(dErr?.message || "empty download");
            return Buffer.from(await blob.arrayBuffer());
          }, `download(${b.id}/${fullPath})`);
          const expectedSize = Number(item.metadata?.size ?? buf.byteLength);
          if (buf.byteLength !== expectedSize) {
            throw new Error(`Size mismatch on ${b.id}/${fullPath}: got ${buf.byteLength}, expected ${expectedSize}`);
          }
          const outFile = path.join(bucketDir, ...fullPath.split("/"));
          mkdirSync(path.dirname(outFile), { recursive: true });
          writeFileSync(outFile, buf);
          objects.push({
            bucket: b.id,
            path: fullPath,
            size: buf.byteLength,
            mimetype: item.metadata?.mimetype ?? "application/octet-stream",
            cacheControl: item.metadata?.cacheControl ?? null,
            eTag: item.metadata?.eTag ?? null,
            created_at: item.created_at,
            updated_at: item.updated_at,
          });
          manifest.total_objects++;
          manifest.total_bytes += buf.byteLength;
        }
      }
      if (items.length < 100) break;
      offset += 100;
    }
  }
  await walk("");
  manifest.buckets.push({
    id: b.id,
    public: b.public,
    file_size_limit: b.file_size_limit,
    allowed_mime_types: b.allowed_mime_types,
    object_count: objects.length,
    total_bytes: objects.reduce((s, o) => s + o.size, 0),
    objects,
  });
  console.log(`  [OK] Bucket '${b.id}': ${objects.length} objects (${objects.reduce((s, o) => s + o.size, 0)} bytes)`);
}

writeFileSync(path.join(metadataDir, "storage_manifest.json"), JSON.stringify(manifest, null, 2));

// Management API GET-only sanitized metadata
async function mgmtGet(ep) {
  const res = await fetch(`https://api.supabase.com${ep}`, {
    method: "GET",
    headers: { Authorization: `Bearer ${mgmtToken}`, Accept: "application/json" },
  });
  if (!res.ok) throw new Error(`Management GET ${ep} failed: ${res.status}`);
  return res.json();
}

const projects = await mgmtGet("/v1/projects");
const proj = Array.isArray(projects) ? projects.find((p) => p.id === sourceRef) : null;
writeFileSync(
  path.join(metadataDir, "source-project.json"),
  JSON.stringify(
    proj
      ? {
          id: proj.id,
          name: proj.name,
          region: proj.region,
          status: proj.status,
          created_at: proj.created_at,
          database: { version: proj.database?.version, postgres_engine: proj.database?.postgres_engine },
        }
      : { id: sourceRef },
    null,
    2
  )
);

const authCfg = await mgmtGet(`/v1/projects/${sourceRef}/config/auth`);
const SAFE_AUTH_KEYS = [
  "site_url", "uri_allow_list", "disable_signup", "mailer_autoconfirm",
  "mailer_allow_unverified_email_sign_ins", "phone_autoconfirm", "sms_autoconfirm",
  "jwt_exp", "refresh_token_rotation_enabled", "security_refresh_token_reuse_interval",
  "security_manual_linking_enabled", "password_min_length", "password_required_characters",
  "smtp_host", "smtp_port", "smtp_sender_name", "smtp_admin_email",
  "external_email_enabled", "external_phone_enabled", "external_anonymous_users_enabled",
  "external_google_enabled", "external_github_enabled", "external_apple_enabled",
  "external_facebook_enabled", "mfa_max_enrolled_factors", "mfa_totp_enroll_enabled",
  "mfa_totp_verify_enabled", "mfa_phone_enroll_enabled", "mfa_phone_verify_enabled"
];
const safeAuthCfg = {};
for (const k of SAFE_AUTH_KEYS) {
  if (k in authCfg) safeAuthCfg[k] = authCfg[k];
}
writeFileSync(path.join(metadataDir, "auth-config-sanitized.json"), JSON.stringify(safeAuthCfg, null, 2));

const funcs = await mgmtGet(`/v1/projects/${sourceRef}/functions`);
writeFileSync(
  path.join(metadataDir, "edge-functions.json"),
  JSON.stringify((Array.isArray(funcs) ? funcs : []).map((f) => ({ slug: f.slug, name: f.name, status: f.status, verify_jwt: f.verify_jwt, version: f.version })), null, 2)
);

const secrets = await mgmtGet(`/v1/projects/${sourceRef}/secrets`);
writeFileSync(
  path.join(metadataDir, "secret-names.json"),
  JSON.stringify((Array.isArray(secrets) ? secrets : []).map((s) => s.name), null, 2)
);
console.log(`  [OK] Storage & sanitized metadata export complete (${manifest.total_objects} objects, ${manifest.total_bytes} bytes).`);
'@

$tempNodeFile = Join-Path $env:TEMP "afsha-backup-helper-$Timestamp.mjs"
Set-Content -LiteralPath $tempNodeFile -Value $nodeBackupScript -Encoding UTF8
$env:BACKUP_STORAGE_DIR = $dirs.Storage
$env:BACKUP_METADATA_DIR = $dirs.Metadata
try {
  & node $tempNodeFile
  if ($LASTEXITCODE -ne 0) { throw "Node storage/metadata backup helper failed (exit $LASTEXITCODE)." }
} finally {
  Remove-Item -LiteralPath $tempNodeFile -Force -ErrorAction SilentlyContinue
  $env:BACKUP_STORAGE_DIR = $null
  $env:BACKUP_METADATA_DIR = $null
}

# 4. Generate SHA-256 Checksums
Write-Host "`n[4/5] Generating SHA-256 checksums for all backup artifacts..." -ForegroundColor Cyan
$checksumFile = Join-Path $dirs.Checksums "sha256sums.txt"
$filesToHash = @()
foreach ($sub in @("database", "auth", "storage", "metadata", "reports")) {
  $subPath = Join-Path $BackupRoot "$sub\$Timestamp"
  if (Test-Path -LiteralPath $subPath) {
    $filesToHash += Get-ChildItem -LiteralPath $subPath -Recurse -File | Sort-Object FullName
  }
}
$hashLines = foreach ($f in $filesToHash) {
  $h = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
  $rel = $f.FullName.Substring($BackupRoot.Length).TrimStart("\")
  "$h  $rel"
}
Write-Utf8NoBomLines -Path $checksumFile -Lines $hashLines
Write-Host "  [OK] Generated $($hashLines.Count) SHA-256 checksums -> $checksumFile" -ForegroundColor Green

# 5. Run Verification Suite
Write-Host "`n[5/5] Verifying backup integrity..." -ForegroundColor Cyan
& (Join-Path $scriptDir "verify-backup.ps1") -BackupRoot $BackupRoot -Timestamp $Timestamp
if ($LASTEXITCODE -ne 0) { throw "Backup verification failed!" }

Write-Host "`nPhase C Backup completed and verified cleanly for timestamp: $Timestamp" -ForegroundColor Green
