<#
.SYNOPSIS
  Rolls back ONLY delta telemetry rows inserted into Mumbai by sync-delta.ps1.

.DESCRIPTION
  Reads a UUID-only delta manifest JSON written by sync-delta.ps1 and deletes only those
  exact primary keys in strict child-to-parent order (visitor_events -> visitor_sessions
  -> visitors) inside a single PostgreSQL transaction on Mumbai (fdrnwbfngmtivfsrdrca).

  Supports -TestRollbackTransaction to validate DELETE syntax, permissions, and FK
  ordering inside a BEGIN ... ROLLBACK transaction with zero persistent changes.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/rollback-delta.ps1 -TestRollbackTransaction
#>
[CmdletBinding()]
param(
  [string]$EnvFile = ".env.migration.local",
  [string]$ManifestPath = "",
  [switch]$TestRollbackTransaction,
  [switch]$Execute
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $scriptDir "check-environment.ps1") -EnvFile $EnvFile -VerifyConnectivity | Out-Null

if ($env:DEST_PROJECT_REF -ne "fdrnwbfngmtivfsrdrca") {
  throw "SAFETY BLOCK: DEST_PROJECT_REF must be fdrnwbfngmtivfsrdrca."
}

$visIds = @()
$sesIds = @()
$evtIds = @()

if (-not [string]::IsNullOrWhiteSpace($ManifestPath)) {
  if (-not (Test-Path -LiteralPath $ManifestPath)) {
    throw "Manifest file not found: $ManifestPath"
  }
  $manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json
  $visIds = @($manifest.inserted_ids.visitors)
  $sesIds = @($manifest.inserted_ids.visitor_sessions)
  $evtIds = @($manifest.inserted_ids.visitor_events)
} elseif (-not $TestRollbackTransaction.IsPresent) {
  throw "Specify -ManifestPath or -TestRollbackTransaction."
} else {
  # Harmless non-existent sentinel UUIDs to validate exact child->parent DELETE execution in a rolled-back transaction
  $sentinel = "00000000-0000-0000-0000-000000000000"
  $visIds = @($sentinel)
  $sesIds = @($sentinel)
  $evtIds = @($sentinel)
}

function Format-UuidArraySql {
  param([string[]]$Ids)
  if ($Ids.Count -eq 0) { return "ARRAY[]::uuid[]" }
  $quoted = ($Ids | ForEach-Object { "'$_'::uuid" }) -join ","
  return "ARRAY[$quoted]"
}

$evtArr = Format-UuidArraySql $evtIds
$sesArr = Format-UuidArraySql $sesIds
$visArr = Format-UuidArraySql $visIds

$txEnd = if ($Execute.IsPresent -and -not $TestRollbackTransaction.IsPresent) { "COMMIT;" } else { "ROLLBACK;" }

$sql = @"
BEGIN;
DELETE FROM public.visitor_events WHERE id = ANY($evtArr);
DELETE FROM public.visitor_sessions WHERE session_id = ANY($sesArr);
DELETE FROM public.visitors WHERE visitor_id = ANY($visArr);
$txEnd
"@

$tmpSql = Join-Path ([System.IO.Path]::GetTempPath()) ("afsha-rollback-test-" + (Get-Date -Format "yyyyMMddHHmmss") + ".sql")
try {
  $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
  [System.IO.File]::WriteAllText($tmpSql, $sql, $utf8NoBom)
  & psql $env:DEST_DB_URL -v ON_ERROR_STOP=1 -f $tmpSql
  if ($LASTEXITCODE -ne 0) { throw "Rollback SQL execution failed." }
  if ($TestRollbackTransaction.IsPresent -or -not $Execute.IsPresent) {
    Write-Host "[OK] Rollback transaction verified cleanly and rolled back (zero changes to Mumbai)." -ForegroundColor Green
  } else {
    Write-Host "[OK] Delta rollback committed cleanly to Mumbai." -ForegroundColor Yellow
  }
} finally {
  if (Test-Path -LiteralPath $tmpSql) {
    Remove-Item -Force -LiteralPath $tmpSql -ErrorAction SilentlyContinue
  }
}
