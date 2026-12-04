<#
.SYNOPSIS
  Captures and optionally applies an append-only telemetry delta from Singapore
  (gpwpeddtczkxhihapjwi) to Mumbai (fdrnwbfngmtivfsrdrca).

.DESCRIPTION
  Reads Singapore inside BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY
  to obtain a point-in-time consistent MVCC snapshot across public tables, checks
  all 22 tables for non-telemetry drift, validates FK targets for missing visitors,
  visitor_sessions, and visitor_events rows, and preserves original IDs and timestamps.

  Defaults to read-only dry-run mode. Pass -Execute ONLY when a production write-freeze
  or owner-authorized two-pass cutover window is active. Writes ONLY missing primary keys
  via ON CONFLICT DO NOTHING inside a single Mumbai transaction and emits a UUID-only
  rollback manifest JSON.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/sync-delta.ps1
#>
[CmdletBinding()]
param(
  [string]$EnvFile = ".env.migration.local",
  [switch]$Execute,
  [string]$ManifestDir = "D:\SupabaseBackups\Afsha-Migration\delta-manifests"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $scriptDir "check-environment.ps1") -EnvFile $EnvFile -VerifyConnectivity | Out-Null

if ($env:SOURCE_PROJECT_REF -ne "gpwpeddtczkxhihapjwi") {
  throw "SAFETY BLOCK: SOURCE_PROJECT_REF must be gpwpeddtczkxhihapjwi."
}
if ($env:DEST_PROJECT_REF -ne "fdrnwbfngmtivfsrdrca") {
  throw "SAFETY BLOCK: DEST_PROJECT_REF must be fdrnwbfngmtivfsrdrca."
}

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$workDir = Join-Path ([System.IO.Path]::GetTempPath()) "afsha-delta-$stamp"
New-Item -ItemType Directory -Force -Path $workDir | Out-Null

try {
  Write-Host "`n=== Phase J1 Delta Inspection (DryRun=$(-not $Execute.IsPresent)) ===" -ForegroundColor Cyan

  $nonTelemetryTables = @(
    "admin_users", "audit_logs", "blog_posts", "categories", "cms_media",
    "cms_page_drafts", "cms_pages", "cms_revisions", "cms_sections",
    "cms_site_setting_drafts", "cms_site_settings", "consent_records",
    "customers", "leads", "marketing_campaigns", "marketing_subscriptions",
    "message_logs", "product_images", "products"
  )

  # 1. Read-only snapshot export of telemetry + parity check from Singapore
  $exportSqlPath = Join-Path $workDir "export_src.sql"
  $srcTablesJsonPath = (Join-Path $workDir "src_non_telemetry_counts.json") -replace '\\', '/'
  $srcVisPath = (Join-Path $workDir "src_visitors.json") -replace '\\', '/'
  $srcSesPath = (Join-Path $workDir "src_sessions.json") -replace '\\', '/'
  $srcEvtPath = (Join-Path $workDir "src_events.json") -replace '\\', '/'

  $nonTelSelects = ($nonTelemetryTables | ForEach-Object { "SELECT '$_' AS tbl, count(*)::int AS cnt FROM public.$_" }) -join " UNION ALL "
  $exportSql = @"
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
\t
\a
\o '$srcTablesJsonPath'
SELECT json_object_agg(tbl, cnt)::text FROM ($nonTelSelects) t;
\o '$srcVisPath'
SELECT coalesce(json_agg(v), '[]'::json)::text FROM (SELECT * FROM public.visitors ORDER BY visitor_id) v;
\o '$srcSesPath'
SELECT coalesce(json_agg(s), '[]'::json)::text FROM (SELECT * FROM public.visitor_sessions ORDER BY session_id) s;
\o '$srcEvtPath'
SELECT coalesce(json_agg(e), '[]'::json)::text FROM (SELECT * FROM public.visitor_events ORDER BY id) e;
\o
COMMIT;
"@
  $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
  [System.IO.File]::WriteAllText($exportSqlPath, $exportSql, $utf8NoBom)
  & psql $env:SOURCE_DB_URL -v ON_ERROR_STOP=1 -f $exportSqlPath | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Failed to snapshot Singapore in REPEATABLE READ READ ONLY." }

  # 2. Read-only Mumbai key/watermark snapshot
  $dstNonTelJsonPath = (Join-Path $workDir "dst_non_telemetry_counts.json") -replace '\\', '/'
  $dstMetaPath = (Join-Path $workDir "dst_meta.json") -replace '\\', '/'
  $dstSqlPath = Join-Path $workDir "inspect_dst.sql"
  $dstSql = @"
BEGIN READ ONLY;
\t
\a
\o '$dstNonTelJsonPath'
SELECT json_object_agg(tbl, cnt)::text FROM ($nonTelSelects) t;
\o '$dstMetaPath'
SELECT json_build_object(
  'customer_ids', (SELECT coalesce(json_agg(id), '[]'::json) FROM public.customers),
  'visitors', (SELECT coalesce(json_agg(json_build_object('visitor_id', visitor_id, 'last_seen_at', last_seen_at, 'updated_at', updated_at)), '[]'::json) FROM public.visitors),
  'sessions', (SELECT coalesce(json_agg(json_build_object('session_id', session_id, 'last_activity_at', last_activity_at, 'page_views_count', page_views_count, 'events_count', events_count)), '[]'::json) FROM public.visitor_sessions),
  'event_ids', (SELECT coalesce(json_agg(id), '[]'::json) FROM public.visitor_events)
)::text;
\o
COMMIT;
"@
  [System.IO.File]::WriteAllText($dstSqlPath, $dstSql, $utf8NoBom)
  & psql $env:DEST_DB_URL -v ON_ERROR_STOP=1 -f $dstSqlPath | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Failed to inspect Mumbai read-only." }

  # 3. Compute exact delta + integrity checks cleanly in Node
  $deltaSummaryPath = Join-Path $workDir "delta_summary.json"
  $deltaVisPath = Join-Path $workDir "delta_visitors.json"
  $deltaSesPath = Join-Path $workDir "delta_sessions.json"
  $deltaEvtPath = Join-Path $workDir "delta_events.json"

  $nodeScript = @'
const fs = require("fs");
const [
  srcCountsFile, dstCountsFile, srcVisFile, srcSesFile, srcEvtFile, dstMetaFile,
  outSummary, outVis, outSes, outEvt
] = process.argv.slice(2);

const srcCounts = JSON.parse(fs.readFileSync(srcCountsFile, "utf8").trim());
const dstCounts = JSON.parse(fs.readFileSync(dstCountsFile, "utf8").trim());
const driftTables = Object.keys(srcCounts).filter((k) => Number(srcCounts[k]) !== Number(dstCounts[k]));

const srcVis = JSON.parse(fs.readFileSync(srcVisFile, "utf8").trim());
const srcSes = JSON.parse(fs.readFileSync(srcSesFile, "utf8").trim());
const srcEvt = JSON.parse(fs.readFileSync(srcEvtFile, "utf8").trim());
const dstMeta = JSON.parse(fs.readFileSync(dstMetaFile, "utf8").trim());

const dstCustSet = new Set(dstMeta.customer_ids);
const dstVisMap = new Map(dstMeta.visitors.map((r) => [r.visitor_id, r]));
const dstSesMap = new Map(dstMeta.sessions.map((r) => [r.session_id, r]));
const dstEvtSet = new Set(dstMeta.event_ids);

const missingVis = srcVis.filter((r) => !dstVisMap.has(r.visitor_id));
const missingSes = srcSes.filter((r) => !dstSesMap.has(r.session_id));
const missingEvt = srcEvt.filter((r) => !dstEvtSet.has(r.id));

const missVisSet = new Set(missingVis.map((r) => r.visitor_id));
const missSesSet = new Set(missingSes.map((r) => r.session_id));

const extraInMumbai = {
  visitors: dstMeta.visitors.filter((r) => !srcVis.some((s) => s.visitor_id === r.visitor_id)).length,
  visitor_sessions: dstMeta.sessions.filter((r) => !srcSes.some((s) => s.session_id === r.session_id)).length,
  visitor_events: dstMeta.event_ids.filter((id) => !srcEvt.some((e) => e.id === id)).length,
};

const existingUpdated = {
  visitors_timestamp_changed: srcVis.filter((s) => {
    const d = dstVisMap.get(s.visitor_id);
    return d && (new Date(d.last_seen_at).getTime() !== new Date(s.last_seen_at).getTime() ||
                 new Date(d.updated_at).getTime() !== new Date(s.updated_at).getTime());
  }).length,
  sessions_metrics_changed: srcSes.filter((s) => {
    const d = dstSesMap.get(s.session_id);
    return d && (Number(d.page_views_count) !== Number(s.page_views_count) ||
                 Number(d.events_count) !== Number(s.events_count));
  }).length,
};

const fkValid = {
  visitors_customers_ok: missingVis.every((v) => !v.customer_id || dstCustSet.has(v.customer_id)),
  sessions_visitors_ok: missingSes.every((s) => dstVisMap.has(s.visitor_id) || missVisSet.has(s.visitor_id)),
  events_refs_ok: missingEvt.every((e) =>
    (dstVisMap.has(e.visitor_id) || missVisSet.has(e.visitor_id)) &&
    (!e.session_id || dstSesMap.has(e.session_id) || missSesSet.has(e.session_id))
  ),
};

fs.writeFileSync(outVis, JSON.stringify(missingVis), "utf8");
fs.writeFileSync(outSes, JSON.stringify(missingSes), "utf8");
fs.writeFileSync(outEvt, JSON.stringify(missingEvt), "utf8");
fs.writeFileSync(outSummary, JSON.stringify({
  non_telemetry_drift_tables: driftTables,
  source_counts: { visitors: srcVis.length, visitor_sessions: srcSes.length, visitor_events: srcEvt.length },
  dest_counts: { visitors: dstMeta.visitors.length, visitor_sessions: dstMeta.sessions.length, visitor_events: dstMeta.event_ids.length },
  missing_counts: { visitors: missingVis.length, visitor_sessions: missingSes.length, visitor_events: missingEvt.length },
  extra_in_mumbai: extraInMumbai,
  existing_row_updates_skipped: existingUpdated,
  fk_valid: fkValid,
  missing_visitor_ids: missingVis.map((v) => v.visitor_id),
  missing_session_ids: missingSes.map((s) => s.session_id),
  missing_event_ids: missingEvt.map((e) => e.id),
}, null, 2), "utf8");
'@
  $nodePath = Join-Path $workDir "compute_delta.cjs"
  Set-Content -Path $nodePath -Value $nodeScript -Encoding UTF8
  & node $nodePath `
    ($srcTablesJsonPath -replace '/', '\') ($dstNonTelJsonPath -replace '/', '\') `
    ($srcVisPath -replace '/', '\') ($srcSesPath -replace '/', '\') `
    ($srcEvtPath -replace '/', '\') ($dstMetaPath -replace '/', '\') `
    $deltaSummaryPath $deltaVisPath $deltaSesPath $deltaEvtPath
  if ($LASTEXITCODE -ne 0) { throw "Delta computation failed." }

  $summary = Get-Content $deltaSummaryPath -Raw | ConvertFrom-Json

  if ($summary.non_telemetry_drift_tables.Count -gt 0) {
    throw "SAFETY STOP: Non-telemetry table drift detected on: $($summary.non_telemetry_drift_tables -join ', '). Full/dedicated table sync required."
  }
  if (-not ($summary.fk_valid.visitors_customers_ok -and $summary.fk_valid.sessions_visitors_ok -and $summary.fk_valid.events_refs_ok)) {
    throw "SAFETY STOP: Foreign key validation failed for missing telemetry rows."
  }
  if ($summary.extra_in_mumbai.visitors -gt 0 -or $summary.extra_in_mumbai.visitor_sessions -gt 0 -or $summary.extra_in_mumbai.visitor_events -gt 0) {
    throw "SAFETY STOP: Extra records exist on Mumbai that are absent on Singapore."
  }

  Write-Host ("  [OK] 19/19 non-telemetry tables match 100%.") -ForegroundColor Green
  Write-Host ("  [OK] visitors:         Source={0} Dest={1} Missing={2} (existing_updates_preserved={3})" -f $summary.source_counts.visitors, $summary.dest_counts.visitors, $summary.missing_counts.visitors, $summary.existing_row_updates_skipped.visitors_timestamp_changed) -ForegroundColor Cyan
  Write-Host ("  [OK] visitor_sessions: Source={0} Dest={1} Missing={2} (existing_updates_preserved={3})" -f $summary.source_counts.visitor_sessions, $summary.dest_counts.visitor_sessions, $summary.missing_counts.visitor_sessions, $summary.existing_row_updates_skipped.sessions_metrics_changed) -ForegroundColor Cyan
  Write-Host ("  [OK] visitor_events:   Source={0} Dest={1} Missing={2}" -f $summary.source_counts.visitor_events, $summary.dest_counts.visitor_events, $summary.missing_counts.visitor_events) -ForegroundColor Cyan
  Write-Host ("  [OK] Parent->child FK integrity verified; 0 extra records in Mumbai.") -ForegroundColor Green

  if (-not $Execute.IsPresent) {
    Write-Host "`nDRY RUN ONLY: Zero writes performed on Singapore or Mumbai. Pass -Execute once write-freeze / cutover approval is granted." -ForegroundColor Yellow
    exit 0
  }

  $totalToInsert = [int]$summary.missing_counts.visitors + [int]$summary.missing_counts.visitor_sessions + [int]$summary.missing_counts.visitor_events
  if ($totalToInsert -eq 0) {
    Write-Host "`nNo missing telemetry rows to insert. Mumbai already has all primary keys." -ForegroundColor Green
    exit 0
  }

  New-Item -ItemType Directory -Force -Path $ManifestDir | Out-Null
  $manifestPath = Join-Path $ManifestDir "delta-manifest-$stamp.json"
  $manifestObj = [ordered]@{
    timestamp = (Get-Date).ToString("o")
    source_ref = $env:SOURCE_PROJECT_REF
    dest_ref = $env:DEST_PROJECT_REF
    pre_sync_dest_counts = $summary.dest_counts
    inserted_ids = [ordered]@{
      visitors = @($summary.missing_visitor_ids)
      visitor_sessions = @($summary.missing_session_ids)
      visitor_events = @($summary.missing_event_ids)
    }
  }
  Set-Content -Path $manifestPath -Value ($manifestObj | ConvertTo-Json -Depth 5) -Encoding UTF8

  $applySqlPath = Join-Path $workDir "apply_delta.sql"
  $visJsonLiteral = (Get-Content $deltaVisPath -Raw).Replace("'", "''")
  $sesJsonLiteral = (Get-Content $deltaSesPath -Raw).Replace("'", "''")
  $evtJsonLiteral = (Get-Content $deltaEvtPath -Raw).Replace("'", "''")

  $applySql = @"
BEGIN;
SET LOCAL standard_conforming_strings = on;
INSERT INTO public.visitors
SELECT * FROM jsonb_populate_recordset(NULL::public.visitors, '$visJsonLiteral'::jsonb)
ON CONFLICT (visitor_id) DO NOTHING;

INSERT INTO public.visitor_sessions
SELECT * FROM jsonb_populate_recordset(NULL::public.visitor_sessions, '$sesJsonLiteral'::jsonb)
ON CONFLICT (session_id) DO NOTHING;

INSERT INTO public.visitor_events
SELECT * FROM jsonb_populate_recordset(NULL::public.visitor_events, '$evtJsonLiteral'::jsonb)
ON CONFLICT (id) DO NOTHING;
COMMIT;
"@
  [System.IO.File]::WriteAllText($applySqlPath, $applySql, $utf8NoBom)
  & psql $env:DEST_DB_URL -v ON_ERROR_STOP=1 -f $applySqlPath
  if ($LASTEXITCODE -ne 0) { throw "Transactional delta insert failed (transaction rolled back)." }

  Write-Host "`n[OK] Delta synchronized cleanly to Mumbai! Rollback manifest saved to: $manifestPath" -ForegroundColor Green
} finally {
  if (Test-Path -LiteralPath $workDir) {
    Remove-Item -Recurse -Force -LiteralPath $workDir -ErrorAction SilentlyContinue
  }
}
