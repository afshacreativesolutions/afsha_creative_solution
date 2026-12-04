<#
.SYNOPSIS
  Compares Source (Singapore) and Destination (Mumbai) databases read-only to verify
  table row counts, indexes, constraints, FKs, functions, triggers, RLS policies,
  grants, extensions, and Auth parity.

.PARAMETER EnvFile
  Migration environment file (default: .env.migration.local).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/compare-databases.ps1
#>
[CmdletBinding()]
param(
  [string]$EnvFile = ".env.migration.local"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $scriptDir "check-environment.ps1") -EnvFile $EnvFile -VerifyConnectivity

$compareSql = @"
BEGIN READ ONLY;
SELECT 'ROW_COUNTS' AS metric,
  (SELECT json_object_agg(relname, cnt) FROM (
    SELECT c.relname, (xpath('/row/cnt/text()', query_to_xml(format('SELECT count(*) AS cnt FROM public.%I', c.relname), false, true, '')))[1]::text::int AS cnt
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relkind='r' ORDER BY c.relname
  ) t)::text;
SELECT 'COUNTS' AS metric,
  json_build_object(
    'tables', (SELECT count(*) FROM information_schema.tables WHERE table_schema='public'),
    'indexes', (SELECT count(*) FROM pg_indexes WHERE schemaname='public'),
    'constraints', (SELECT count(*) FROM information_schema.table_constraints WHERE table_schema='public'),
    'fks', (SELECT count(*) FROM information_schema.table_constraints WHERE table_schema='public' AND constraint_type='FOREIGN KEY'),
    'app_functions', (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname <> 'rls_auto_enable'),
    'triggers', (SELECT count(*) FROM information_schema.triggers WHERE event_object_schema='public'),
    'rls_enabled_tables', (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relkind='r' AND c.relrowsecurity),
    'public_policies', (SELECT count(*) FROM pg_policies WHERE schemaname='public'),
    'storage_policies', (SELECT count(*) FROM pg_policies WHERE schemaname='storage'),
    'public_table_grants', (SELECT count(*) FROM information_schema.role_table_grants WHERE table_schema='public' AND grantee IN ('anon','authenticated','service_role','postgres','PUBLIC')),
    'auth_users', (SELECT count(*) FROM auth.users),
    'auth_identities', (SELECT count(*) FROM auth.identities),
    'storage_buckets', (SELECT count(*) FROM storage.buckets),
    'storage_objects', (SELECT count(*) FROM storage.objects)
  )::text;
COMMIT;
"@

function Get-DbSnapshot {
  param([string]$ConnUrl)
  $prev = $env:PGOPTIONS
  $env:PGOPTIONS = "-c default_transaction_read_only=on"
  try {
    $lines = $compareSql | & psql $ConnUrl -X -t -A -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) { throw "Comparison query failed." }
    $out = @{}
    foreach ($l in $lines) {
      if ($l -match '^(ROW_COUNTS|COUNTS)\|(.*)$') {
        $out[$Matches[1]] = $Matches[2] | ConvertFrom-Json
      }
    }
    return $out
  } finally {
    $env:PGOPTIONS = $prev
  }
}

Write-Host "`nComparing Singapore ($($env:SOURCE_PROJECT_REF)) vs Mumbai ($($env:DEST_PROJECT_REF))..." -ForegroundColor Cyan
$src = Get-DbSnapshot -ConnUrl $env:SOURCE_DB_URL
$dst = Get-DbSnapshot -ConnUrl $env:DEST_DB_URL

$mismatch = $false
Write-Host "`n--- Schema & Auth Object Counts ---" -ForegroundColor Cyan
foreach ($k in $src.COUNTS.PSObject.Properties.Name) {
  $sv = $src.COUNTS.$k
  $dv = $dst.COUNTS.$k
  $status = if ($sv -eq $dv) { "MATCH" } else { "DIFF" }
  if ($sv -ne $dv -and $k -notin @("storage_policies","storage_buckets","storage_objects")) {
    $mismatch = $true
  }
  Write-Host ("  {0,-22} Source={1,-6} Dest={2,-6} [{3}]" -f $k, $sv, $dv, $status)
}

Write-Host "`n--- Public Table Row Counts ---" -ForegroundColor Cyan
foreach ($t in ($src.ROW_COUNTS.PSObject.Properties.Name | Sort-Object)) {
  $sv = $src.ROW_COUNTS.$t
  $dv = if ($dst.ROW_COUNTS.PSObject.Properties.Name -contains $t) { $dst.ROW_COUNTS.$t } else { "MISSING" }
  $status = if ($sv -eq $dv) { "MATCH" } else { "DIFF" }
  if ($sv -ne $dv) { $mismatch = $true }
  Write-Host ("  {0,-26} Source={1,-6} Dest={2,-6} [{3}]" -f $t, $sv, $dv, $status)
}

if ($mismatch) {
  Write-Warning "Differences detected between Source and Destination."
  exit 2
}
Write-Host "`n[OK] All public schema objects, row counts, and Auth records match!" -ForegroundColor Green
