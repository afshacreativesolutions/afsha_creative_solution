<#
.SYNOPSIS
  Restores Auth users/identities (Phase E) followed by the public application
  database (Phase D) into the Mumbai Supabase destination project (fdrnwbfngmtivfsrdrca).

.DESCRIPTION
  Strictly targets DEST_PROJECT_REF (fdrnwbfngmtivfsrdrca) and never writes to Singapore.
  Execution sequence:
  1. Validates tools, .env.migration.local, and project references (check-environment.ps1).
  2. Verifies local backup integrity and SHA-256 digests (verify-backup.ps1).
  3. Verifies destination Mumbai auth.users, auth.identities, and public tables are empty.
  4. Phase E: Decrypts auth_export.enc in memory via DPAPI and inserts auth.users +
     auth.identities transactionally via psql stdin (omitting generated columns).
  5. Verifies Phase E Auth restoration before continuing.
  6. Phase D: Restores public schema, data, constraints, indexes, functions, triggers,
     RLS policies, and grants using ONLY public_full_filtered.list and public_full.dump
     with --single-transaction --exit-on-error --no-owner.
  7. Does NOT touch Storage buckets/objects or storage.objects policies (Phase F).

.PARAMETER EnvFile
  Migration environment file (default: .env.migration.local).

.PARAMETER BackupRoot
  Backup root directory (default: D:\SupabaseBackups\Afsha-Migration).

.PARAMETER Timestamp
  Backup timestamp to restore (default: 20261129-175724).

.PARAMETER DryRun
  Validates environment, backup, and destination emptiness without writing anything.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/restore-database.ps1 -Timestamp 20261129-175724 -DryRun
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
Write-Host "Operation Mode      : Phase E (Auth User/Identity) -> Phase D (pg_restore public)"
Write-Host "Backup Timestamp    : $Timestamp"

# Step 2: Re-verify backup integrity before any write
& (Join-Path $scriptDir "verify-backup.ps1") -BackupRoot $BackupRoot -Timestamp $Timestamp

# Step 3: Verify destination Mumbai is clean/empty before writing
Write-Host "`nChecking destination Mumbai cleanliness (read-only)..." -ForegroundColor Cyan
$prevPgOpt = $env:PGOPTIONS
$env:PGOPTIONS = "-c default_transaction_read_only=on"
try {
  $destState = & psql $env:DEST_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c "SELECT (SELECT count(*) FROM auth.users), (SELECT count(*) FROM auth.identities), (SELECT count(*) FROM information_schema.tables WHERE table_schema='public'), (SELECT count(*) FROM storage.buckets);"
  if ($LASTEXITCODE -ne 0) { throw "Failed inspecting Mumbai destination state." }
  $parts = $destState.Trim() -split "\|"
  $destUsers = [int]$parts[0]; $destIdentities = [int]$parts[1]; $destTables = [int]$parts[2]; $destBuckets = [int]$parts[3]
  Write-Host "  Mumbai state -> auth.users=$destUsers, auth.identities=$destIdentities, public tables=$destTables, storage.buckets=$destBuckets"
  if ($destTables -ne 0) {
    throw "SAFETY BLOCK: Destination Mumbai public schema is NOT empty (tables=$destTables). Refusing to overwrite."
  }
  $phaseEAlreadyDone = ($destUsers -eq 1 -and $destIdentities -eq 1)
  if (-not $phaseEAlreadyDone -and ($destUsers -ne 0 -or $destIdentities -ne 0)) {
    throw "SAFETY BLOCK: Unexpected Auth state on Mumbai (users=$destUsers, identities=$destIdentities)."
  }
} finally {
  $env:PGOPTIONS = $prevPgOpt
}
Write-Host "  [OK] Destination Mumbai public schema confirmed empty (Phase E already present=$phaseEAlreadyDone)." -ForegroundColor Green

$dumpFile    = Join-Path $BackupRoot "database\$Timestamp\public_full.dump"
$listFile    = Join-Path $BackupRoot "database\$Timestamp\public_full_filtered.list"
$restoreList = Join-Path $BackupRoot "database\$Timestamp\public_full_restore.list"
$encFile     = Join-Path $BackupRoot "auth\$Timestamp\auth_export.enc"
$keyFile     = Join-Path $BackupRoot "auth\$Timestamp\auth_export.key.dpapi"

# Build non-destructive public_full_restore.list excluding the 6 Supabase-managed schema bootstrap/default-ACL entries
$filteredLines = Get-Content -LiteralPath $listFile
$excludePattern = '^\d+;\s+\d+\s+\d+\s+(SCHEMA - public\b|COMMENT - SCHEMA public\b|ACL - SCHEMA public\b|DEFAULT ACL public .* supabase_admin$)'
$excludedLines = @($filteredLines | Where-Object { $_ -match $excludePattern })
$restoreLines  = @($filteredLines | Where-Object { $_ -notmatch $excludePattern })
if ($excludedLines.Count -ne 6) {
  throw "Unexpected TOC filter count: expected 6 excluded Supabase-managed entries, got $($excludedLines.Count)."
}
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllLines($restoreList, $restoreLines, $utf8NoBom)
Write-Host "  [OK] Verified public_full_restore.list (excluded 6 Supabase-managed entries; retained $(@($restoreLines | Where-Object { $_ -and -not $_.StartsWith(';') }).Count) TOC entries)." -ForegroundColor Green

if ($DryRun) {
  Write-Host "`n[DRY RUN] Would execute:" -ForegroundColor Yellow
  if (-not $phaseEAlreadyDone) {
    Write-Host "  1. Phase E: Decrypt $encFile in-memory and INSERT 1 auth.users + 1 auth.identities row into $expectedDestRef."
  } else {
    Write-Host "  1. Phase E: Already present on $expectedDestRef; verify read-only only."
  }
  Write-Host "  2. Phase D: pg_restore --use-list=`"$restoreList`" --single-transaction --exit-on-error --no-owner -d <DEST_DB_URL> `"$dumpFile`""
  exit 0
}

# Step 4: Execute Phase E only if not already restored
if (-not $phaseEAlreadyDone) {
Write-Host "`n[Phase E] Restoring Auth user and identity to Mumbai ($expectedDestRef)..." -ForegroundColor Cyan
Add-Type -AssemblyName System.Security
$encBytes = [System.IO.File]::ReadAllBytes($encFile)
$keyFileBytes = [System.IO.File]::ReadAllBytes($keyFile)
$keyBundle = [System.Security.Cryptography.ProtectedData]::Unprotect(
  $keyFileBytes,
  $null,
  [System.Security.Cryptography.DataProtectionScope]::CurrentUser
)
$aesKey  = $keyBundle[0..31]
$hmacKey = $keyBundle[32..63]

$iv = $encBytes[0..15]
$cipherLen = $encBytes.Length - 16 - 32
$cipherBytes = $encBytes[16..(16 + $cipherLen - 1)]
$storedTag = $encBytes[(16 + $cipherLen)..($encBytes.Length - 1)]

$hmac = New-Object System.Security.Cryptography.HMACSHA256(,$hmacKey)
$computedTag = $hmac.ComputeHash($encBytes, 0, 16 + $cipherLen)
$hmac.Dispose()
if ([Convert]::ToBase64String($storedTag) -ne [Convert]::ToBase64String($computedTag)) {
  throw "Auth backup HMAC verification failed."
}

$aes = [System.Security.Cryptography.Aes]::Create()
$aes.KeySize = 256
$aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
$aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
$aes.Key = $aesKey
$aes.IV = $iv
$decryptor = $aes.CreateDecryptor()
$plainBytes = $decryptor.TransformFinalBlock($cipherBytes, 0, $cipherBytes.Length)
$decryptor.Dispose()
$aes.Dispose()

$authJsonStr = [System.Text.Encoding]::UTF8.GetString($plainBytes)
$randTag = "auth_" + ([Guid]::NewGuid().ToString("N"))

$authSql = @"
\set ON_ERROR_STOP on
BEGIN;

WITH payload AS (
  SELECT `$$($randTag)`$$authJsonStr`$$($randTag)`$::jsonb AS doc
),
src_users AS (
  SELECT * FROM jsonb_to_recordset((SELECT doc->'users' FROM payload)) AS x(
    instance_id uuid, id uuid, aud varchar, role varchar, email varchar, encrypted_password varchar,
    email_confirmed_at timestamptz, invited_at timestamptz, confirmation_token varchar, confirmation_sent_at timestamptz,
    recovery_token varchar, recovery_sent_at timestamptz, email_change_token_new varchar, email_change varchar,
    email_change_sent_at timestamptz, last_sign_in_at timestamptz, raw_app_meta_data jsonb, raw_user_meta_data jsonb,
    is_super_admin boolean, created_at timestamptz, updated_at timestamptz, phone text, phone_confirmed_at timestamptz,
    phone_change text, phone_change_token varchar, phone_change_sent_at timestamptz,
    email_change_token_current varchar, email_change_confirm_status smallint, banned_until timestamptz,
    reauthentication_token varchar, reauthentication_sent_at timestamptz, is_sso_user boolean,
    deleted_at timestamptz, is_anonymous boolean
  )
)
INSERT INTO auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, invited_at, confirmation_token, confirmation_sent_at,
  recovery_token, recovery_sent_at, email_change_token_new, email_change,
  email_change_sent_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
  is_super_admin, created_at, updated_at, phone, phone_confirmed_at,
  phone_change, phone_change_token, phone_change_sent_at,
  email_change_token_current, email_change_confirm_status, banned_until,
  reauthentication_token, reauthentication_sent_at, is_sso_user,
  deleted_at, is_anonymous
)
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
FROM src_users;

WITH payload AS (
  SELECT `$$($randTag)`$$authJsonStr`$$($randTag)`$::jsonb AS doc
),
src_identities AS (
  SELECT * FROM jsonb_to_recordset((SELECT doc->'identities' FROM payload)) AS x(
    provider_id text, user_id uuid, identity_data jsonb, provider text,
    last_sign_in_at timestamptz, created_at timestamptz, updated_at timestamptz, id uuid
  )
)
INSERT INTO auth.identities (
  provider_id, user_id, identity_data, provider,
  last_sign_in_at, created_at, updated_at, id
)
SELECT
  provider_id, user_id, identity_data, provider,
  last_sign_in_at, created_at, updated_at, id
FROM src_identities;

COMMIT;
"@

$prevOutEnc = [Console]::OutputEncoding
$prevPwshOutEnc = $OutputEncoding
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)
try {
  $authSql | & psql $env:DEST_DB_URL -X -v ON_ERROR_STOP=1
  if ($LASTEXITCODE -ne 0) {
    throw "Phase E Auth restoration failed (psql exit $LASTEXITCODE)."
  }
} finally {
  $OutputEncoding = $prevPwshOutEnc
  [Console]::OutputEncoding = $prevOutEnc
  [Array]::Clear($plainBytes, 0, $plainBytes.Length)
  [Array]::Clear($keyBundle, 0, $keyBundle.Length)
  [Array]::Clear($aesKey, 0, $aesKey.Length)
  [Array]::Clear($hmacKey, 0, $hmacKey.Length)
  $authJsonStr = $null
  $authSql = $null
}
} else {
  Write-Host "`n[Phase E] Auth user and identity already present on Mumbai; skipping Phase E write." -ForegroundColor Cyan
}

# Step 5: Verify Phase E Auth Restoration before continuing to Phase D
Write-Host "`nVerifying Phase E Auth restoration on Mumbai (read-only)..." -ForegroundColor Cyan
$env:PGOPTIONS = "-c default_transaction_read_only=on"
try {
  $authVerifySql = 'SELECT (SELECT count(*) FROM auth.users), (SELECT count(*) FROM auth.users WHERE id=''dceab8d5-d6f8-4ed2-a3a1-840fdf562641'' AND email_confirmed_at IS NOT NULL AND confirmed_at IS NOT NULL AND left(encrypted_password,4)=''$2a$''), (SELECT count(*) FROM auth.identities WHERE user_id=''dceab8d5-d6f8-4ed2-a3a1-840fdf562641'' AND provider=''email'' AND email IS NOT NULL);'
  $authVerify = & psql $env:DEST_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c $authVerifySql
  if ($LASTEXITCODE -ne 0) { throw "Phase E verification query failed." }
  $vParts = $authVerify.Trim() -split "\|"
  if ($vParts[0] -ne "1" -or $vParts[1] -ne "1" -or $vParts[2] -ne "1") {
    throw "Phase E verification mismatch: users=$($vParts[0]), valid_user=$($vParts[1]), valid_identity=$($vParts[2])"
  }
  Write-Host "  [OK] Phase E verified: 1 auth.users row (UUID & `$2a`$ hash preserved, confirmed_at computed) + 1 auth.identities row (email computed)." -ForegroundColor Green
} finally {
  $env:PGOPTIONS = $prevPgOpt
}

# Step 6: Execute Phase D (pg_restore public_full.dump using public_full_restore.list)
Write-Host "`n[Phase D] Restoring application database (public schema + data) via pg_restore..." -ForegroundColor Cyan
& pg_restore --use-list=$restoreList --single-transaction --exit-on-error --no-owner -d $env:DEST_DB_URL $dumpFile
if ($LASTEXITCODE -ne 0) {
  throw "Phase D pg_restore failed (exit $LASTEXITCODE). Transactional restore rolled back."
}
Write-Host "  [OK] Phase D pg_restore completed cleanly in a single transaction." -ForegroundColor Green
