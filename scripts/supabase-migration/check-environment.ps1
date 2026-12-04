<#
.SYNOPSIS
  Validates local CLI tools, gitignore safety, and migration environment variables
  for the Afsha Creative Solutions Singapore-to-Mumbai Supabase migration.

.DESCRIPTION
  Read-only validation script. Loads .env.migration.local (and .env.local for
  source Supabase API credentials if not set in .env.migration.local), verifies
  PostgreSQL 17.12 tools and Supabase CLI availability, validates project refs
  without printing secrets, and optionally tests read-only DB connectivity.

.PARAMETER EnvFile
  Path to the migration environment file (default: .env.migration.local).

.PARAMETER SourceAppEnvFile
  Path to the application env file providing source API URL/keys (default: .env.local).

.PARAMETER VerifyConnectivity
  Switch to perform read-only PostgreSQL SELECT version() connectivity checks.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/check-environment.ps1 -VerifyConnectivity
#>
[CmdletBinding()]
param(
  [string]$EnvFile = ".env.migration.local",
  [string]$SourceAppEnvFile = ".env.local",
  [switch]$VerifyConnectivity
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Ensure User PATH additions (PostgreSQL 17.12 & Supabase CLI) are visible in current session
$env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")

function Import-EnvFileIfPresent {
  param([string]$Path, [switch]$DoNotOverwrite)
  if (-not (Test-Path -LiteralPath $Path)) {
    return $false
  }
  foreach ($line in Get-Content -LiteralPath $Path) {
    $trimmed = $line.Trim()
    if (-not $trimmed -or $trimmed.StartsWith("#")) { continue }
    if ($trimmed -match "^([A-Za-z_][A-Za-z0-9_]*)=(.*)$") {
      $key = $Matches[1]
      $val = $Matches[2].Trim()
      if (($val.StartsWith('"') -and $val.EndsWith('"')) -or ($val.StartsWith("'") -and $val.EndsWith("'"))) {
        $val = $val.Substring(1, $val.Length - 2)
      }
      if ($DoNotOverwrite -and [Environment]::GetEnvironmentVariable($key, "Process")) {
        continue
      }
      [Environment]::SetEnvironmentVariable($key, $val, "Process")
    }
  }
  return $true
}

function Test-PostgresUriSafe {
  param([string]$Name, [string]$Value)
  if ([string]::IsNullOrWhiteSpace($Value)) {
    throw "Missing required PostgreSQL URI variable: $Name"
  }
  try {
    $uri = [System.Uri]$Value
    if ($uri.Scheme -notin @("postgres", "postgresql")) {
      throw "$Name must start with postgres:// or postgresql://"
    }
    if ([string]::IsNullOrWhiteSpace($uri.Host) -or -not $uri.UserInfo.Contains(":")) {
      throw "$Name is missing host, user, or password component."
    }
    Write-Host "  [OK] $Name -> host=$($uri.Host) port=$($uri.Port)" -ForegroundColor Green
  } catch {
    throw "Invalid PostgreSQL connection string for $Name ($($_.Exception.Message))"
  }
}

Write-Host "=== Afsha Supabase Migration: Environment & Tooling Check ===" -ForegroundColor Cyan

# 1. Check required CLI tools
foreach ($tool in @("node", "psql", "pg_dump", "pg_restore", "supabase", "git")) {
  $cmd = Get-Command $tool -ErrorAction SilentlyContinue
  if (-not $cmd) {
    throw "Required tool '$tool' not found in PATH."
  }
  if ($tool -in @("psql", "pg_dump", "pg_restore")) {
    $ver = & $cmd.Source --version
    Write-Host "  [OK] $ver" -ForegroundColor Green
  } elseif ($tool -eq "supabase") {
    $ver = & $cmd.Source --version
    Write-Host "  [OK] supabase CLI $ver" -ForegroundColor Green
  } else {
    Write-Host "  [OK] $tool ($($cmd.Source))" -ForegroundColor Green
  }
}

# 2. Verify .gitignore covers .env.migration.local
$ignoreCheck = & git check-ignore -q $EnvFile
if ($LASTEXITCODE -ne 0) {
  throw "SAFETY BLOCK: '$EnvFile' is NOT ignored by Git (.gitignore). Refusing to continue."
}
Write-Host "  [OK] Git ignore verified for $EnvFile" -ForegroundColor Green

# 3. Load env files safely
if (-not (Import-EnvFileIfPresent -Path $EnvFile)) {
  throw "Migration env file not found: $EnvFile"
}
if (Test-Path -LiteralPath $SourceAppEnvFile) {
  Import-EnvFileIfPresent -Path $SourceAppEnvFile -DoNotOverwrite | Out-Null
}

# Map fallback source API vars from .env.local if not explicitly set as SOURCE_*
if (-not $env:SOURCE_SUPABASE_URL -and $env:NEXT_PUBLIC_SUPABASE_URL) {
  $env:SOURCE_SUPABASE_URL = $env:NEXT_PUBLIC_SUPABASE_URL
}
if (-not $env:SOURCE_SUPABASE_SERVICE_ROLE_KEY -and $env:SUPABASE_SERVICE_ROLE_KEY) {
  $env:SOURCE_SUPABASE_SERVICE_ROLE_KEY = $env:SUPABASE_SERVICE_ROLE_KEY
}

# 4. Validate project references and URIs (no secrets printed)
$expectedSourceRef = "gpwpeddtczkxhihapjwi"
if ($env:SOURCE_PROJECT_REF -ne $expectedSourceRef) {
  throw "SOURCE_PROJECT_REF mismatch: expected '$expectedSourceRef', got '$($env:SOURCE_PROJECT_REF)'."
}
if ([string]::IsNullOrWhiteSpace($env:DEST_PROJECT_REF)) {
  throw "DEST_PROJECT_REF is missing."
}
if ($env:DEST_PROJECT_REF -eq $env:SOURCE_PROJECT_REF) {
  throw "SAFETY BLOCK: DEST_PROJECT_REF equals SOURCE_PROJECT_REF!"
}

Write-Host "  [OK] Source Project Ref: $($env:SOURCE_PROJECT_REF) (Singapore)" -ForegroundColor Green
Write-Host "  [OK] Dest Project Ref:   $($env:DEST_PROJECT_REF) (Mumbai)" -ForegroundColor Green

if ($env:SOURCE_SUPABASE_URL -notmatch "^https://$($env:SOURCE_PROJECT_REF)\.supabase\.co/?$") {
  throw "SOURCE_SUPABASE_URL does not match SOURCE_PROJECT_REF ($($env:SOURCE_PROJECT_REF))."
}
if ($env:DEST_SUPABASE_URL -notmatch "^https://$($env:DEST_PROJECT_REF)\.supabase\.co/?$") {
  throw "DEST_SUPABASE_URL does not match DEST_PROJECT_REF ($($env:DEST_PROJECT_REF))."
}

foreach ($secretVar in @("SOURCE_SUPABASE_SERVICE_ROLE_KEY", "DEST_SUPABASE_ANON_KEY", "DEST_SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_ACCESS_TOKEN")) {
  $val = [Environment]::GetEnvironmentVariable($secretVar, "Process")
  if ([string]::IsNullOrWhiteSpace($val)) {
    throw "Missing required credential variable: $secretVar"
  }
  Write-Host "  [OK] $secretVar is set (value redacted)" -ForegroundColor Green
}

Test-PostgresUriSafe -Name "SOURCE_DB_URL" -Value $env:SOURCE_DB_URL
Test-PostgresUriSafe -Name "DEST_DB_URL" -Value $env:DEST_DB_URL

# 5. Optional read-only DB connectivity test
if ($VerifyConnectivity) {
  Write-Host "`nTesting read-only PostgreSQL connectivity..." -ForegroundColor Cyan
  $prevPgOpt = $env:PGOPTIONS
  $env:PGOPTIONS = "-c default_transaction_read_only=on"
  try {
    $srcVer = & psql $env:SOURCE_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c "SELECT version();"
    if ($LASTEXITCODE -ne 0) { throw "Source psql connectivity failed." }
    Write-Host "  [OK] Source DB connected: $($srcVer.Split(',')[0])" -ForegroundColor Green

    $dstVer = & psql $env:DEST_DB_URL -X -t -A -v ON_ERROR_STOP=1 -c "SELECT version();"
    if ($LASTEXITCODE -ne 0) { throw "Destination psql connectivity failed." }
    Write-Host "  [OK] Dest DB connected:   $($dstVer.Split(',')[0])" -ForegroundColor Green
  } finally {
    $env:PGOPTIONS = $prevPgOpt
  }
}

Write-Host "`nEnvironment check passed." -ForegroundColor Green
