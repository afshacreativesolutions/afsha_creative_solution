<#
.SYNOPSIS
  Verifies integrity, readability, completeness, encryption, and SHA-256
  checksums for a backup created under D:\SupabaseBackups\Afsha-Migration\.

.DESCRIPTION
  Read-only verification against local backup files. Checks:
  - Expected directory layout and required files exist and are non-empty.
  - Plaintext SQL files contain no secret patterns and public_schema.sql excludes
    rls_auto_enable().
  - pg_restore --list validates public_full.dump archive readability.
  - Encrypted Auth bundle decrypts in-memory cleanly using DPAPI and validates
    user/identity counts & UUID without printing sensitive data.
  - Storage object counts and byte totals on disk match storage_manifest.json.
  - Every file in sha256sums.txt matches its computed SHA-256 digest.

.PARAMETER BackupRoot
  Root backup directory (default: D:\SupabaseBackups\Afsha-Migration).

.PARAMETER Timestamp
  Backup timestamp folder to verify (defaults to latest timestamp under checksums/).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/verify-backup.ps1
#>
[CmdletBinding()]
param(
  [string]$BackupRoot = "D:\SupabaseBackups\Afsha-Migration",
  [string]$Timestamp = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")

if ([string]::IsNullOrWhiteSpace($Timestamp)) {
  $chkRoot = Join-Path $BackupRoot "checksums"
  if (-not (Test-Path -LiteralPath $chkRoot)) {
    throw "No checksums directory found at $chkRoot"
  }
  $latest = Get-ChildItem -LiteralPath $chkRoot -Directory | Sort-Object Name -Descending | Select-Object -First 1
  if (-not $latest) { throw "No backup timestamps found under $chkRoot" }
  $Timestamp = $latest.Name
}

Write-Host "=== Verifying Backup Timestamp: $Timestamp ===" -ForegroundColor Cyan

$requiredFiles = @(
  "database\$Timestamp\public_schema_raw.sql",
  "database\$Timestamp\public_schema.sql",
  "database\$Timestamp\public_data.sql",
  "database\$Timestamp\public_full.dump",
  "database\$Timestamp\public_full_filtered.list",
  "database\$Timestamp\storage_policies.sql",
  "auth\$Timestamp\auth_export.enc",
  "auth\$Timestamp\auth_export.key.dpapi",
  "auth\$Timestamp\auth_summary.json",
  "metadata\$Timestamp\storage-buckets.json",
  "metadata\$Timestamp\storage_manifest.json",
  "metadata\$Timestamp\extensions_inventory.json",
  "metadata\$Timestamp\table_row_counts.json",
  "metadata\$Timestamp\source-project.json",
  "metadata\$Timestamp\auth-config-sanitized.json",
  "checksums\$Timestamp\sha256sums.txt"
)

foreach ($rel in $requiredFiles) {
  $full = Join-Path $BackupRoot $rel
  if (-not (Test-Path -LiteralPath $full)) {
    throw "MISSING backup file: $full"
  }
  $len = (Get-Item -LiteralPath $full).Length
  if ($len -le 0) {
    throw "EMPTY backup file: $full"
  }
}
Write-Host "  [OK] All $($requiredFiles.Count) required metadata/database/auth files exist and are non-empty." -ForegroundColor Green

# Verify SQL files readability and absence of secrets
foreach ($sqlRel in @("database\$Timestamp\public_schema.sql", "database\$Timestamp\public_data.sql", "database\$Timestamp\storage_policies.sql")) {
  $full = Join-Path $BackupRoot $sqlRel
  $rawBytes = [System.IO.File]::ReadAllBytes($full)
  if ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 239 -and $rawBytes[1] -eq 187 -and $rawBytes[2] -eq 191) {
    throw "ENCODING FAILURE: UTF-8 BOM detected in $sqlRel (psql requires BOM-free UTF-8)."
  }
  $content = Get-Content -LiteralPath $full -Raw
  if ($content -match 'SUPABASE_SERVICE_ROLE_KEY|postgres://|postgresql://|\$2a\$|\$2b\$') {
    throw "SECURITY FAILURE: Secret or hash pattern found in $sqlRel"
  }
}
$cleanSchema = Get-Content -LiteralPath (Join-Path $BackupRoot "database\$Timestamp\public_schema.sql") -Raw
if ($cleanSchema -match "rls_auto_enable") {
  throw "Schema filter check failed: rls_auto_enable still present in public_schema.sql"
}

$toc = & pg_restore --list (Join-Path $BackupRoot "database\$Timestamp\public_full.dump")
if ($LASTEXITCODE -ne 0 -or $toc.Count -lt 20) {
  throw "pg_restore --list verification failed for public_full.dump"
}
Write-Host "  [OK] SQL backups readable, secret-free, filtered cleanly, and pg_restore TOC verified ($($toc.Count) entries)." -ForegroundColor Green

# Verify Encrypted Auth Backup decrypts cleanly in-memory (no secrets printed)
Add-Type -AssemblyName System.Security
$encBytes = [System.IO.File]::ReadAllBytes((Join-Path $BackupRoot "auth\$Timestamp\auth_export.enc"))
$keyFileBytes = [System.IO.File]::ReadAllBytes((Join-Path $BackupRoot "auth\$Timestamp\auth_export.key.dpapi"))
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
  throw "HMAC verification FAILED on auth_export.enc!"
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

$authObj = ([System.Text.Encoding]::UTF8.GetString($plainBytes)) | ConvertFrom-Json
$userCount = @($authObj.users).Count
$idCount = @($authObj.identities).Count
$hasExpectedUuid = @($authObj.users | Where-Object { $_.id -eq "dceab8d5-d6f8-4ed2-a3a1-840fdf562641" }).Count -eq 1
$hasHash = @($authObj.users | Where-Object { $_.encrypted_password -match '^\$2[aby]\$' }).Count -eq $userCount

[Array]::Clear($plainBytes, 0, $plainBytes.Length)
[Array]::Clear($keyBundle, 0, $keyBundle.Length)
[Array]::Clear($aesKey, 0, $aesKey.Length)
[Array]::Clear($hmacKey, 0, $hmacKey.Length)
$authObj = $null

if ($userCount -lt 1 -or $idCount -lt 1 -or -not $hasExpectedUuid -or -not $hasHash) {
  throw "Auth encrypted payload verification failed (users=$userCount identities=$idCount expectedUuid=$hasExpectedUuid hasHash=$hasHash)."
}
Write-Host "  [OK] Encrypted Auth payload verified (HMAC-SHA256 valid, $userCount user, $idCount identity, UUID & bcrypt hash preserved)." -ForegroundColor Green

# Verify Storage objects on disk match storage_manifest.json
$manifest = Get-Content -LiteralPath (Join-Path $BackupRoot "metadata\$Timestamp\storage_manifest.json") -Raw | ConvertFrom-Json
$diskStorageFiles = Get-ChildItem -LiteralPath (Join-Path $BackupRoot "storage\$Timestamp") -Recurse -File
$diskBytes = ($diskStorageFiles | Measure-Object -Property Length -Sum).Sum
if ($diskStorageFiles.Count -ne $manifest.total_objects -or $diskBytes -ne $manifest.total_bytes) {
  throw "Storage verification mismatch: disk files=$($diskStorageFiles.Count) ($diskBytes B), manifest=$($manifest.total_objects) ($($manifest.total_bytes) B)"
}
foreach ($b in $manifest.buckets) {
  foreach ($obj in $b.objects) {
    $expectedPath = Join-Path (Join-Path $BackupRoot "storage\$Timestamp\$($b.id)") ($obj.path -replace "/", "\")
    if (-not (Test-Path -LiteralPath $expectedPath)) {
      throw "Missing Storage object on disk: $($b.id)/$($obj.path)"
    }
    $actualLen = (Get-Item -LiteralPath $expectedPath).Length
    if ($actualLen -ne $obj.size) {
      throw "Size mismatch for Storage object $($b.id)/$($obj.path): disk=$actualLen, manifest=$($obj.size)"
    }
  }
}
Write-Host "  [OK] Storage backup verified: $($diskStorageFiles.Count) objects, $diskBytes bytes across $($manifest.buckets.Count) buckets." -ForegroundColor Green

# Verify every SHA-256 checksum
$sumLines = Get-Content -LiteralPath (Join-Path $BackupRoot "checksums\$Timestamp\sha256sums.txt")
$verifiedCount = 0
foreach ($line in $sumLines) {
  if ($line -match "^([a-f0-9]{64})  (.+)$") {
    $expectedHash = $Matches[1]
    $relPath = $Matches[2]
    $fullPath = Join-Path $BackupRoot $relPath
    if (-not (Test-Path -LiteralPath $fullPath)) {
      throw "Checksum target missing: $relPath"
    }
    $actualHash = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $expectedHash) {
      throw "SHA-256 MISMATCH on $relPath"
    }
    $verifiedCount++
  } else {
    throw "Invalid checksum line format: $line"
  }
}
Write-Host "  [OK] SHA-256 verification passed for all $verifiedCount files." -ForegroundColor Green
