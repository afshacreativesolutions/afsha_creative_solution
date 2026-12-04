# Phase J1: Final Delta Synchronization, Write-Freeze & Rollback Plan

**Source Project:** `gpwpeddtczkxhihapjwi` (Singapore, `ap-southeast-1`, live production — untouched)  
**Destination Project:** `fdrnwbfngmtivfsrdrca` (Mumbai, `ap-south-1`, migration target)  
**Status:** **COMPLETED (Option A Write-Freeze Active & Final Delta Synchronized)** — `22 / 22` tables (`100%` row parity), Auth, Storage, RLS, and manifest rollback verified; awaiting Phase J2 approval (production Vercel Firewall write-freeze intentionally kept active until Phase J2).

---

## 1. Current Verified State & Delta Inventory (Read-Only MVCC Snapshot)

Verified via [`scripts/supabase-migration/sync-delta.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/sync-delta.ps1) (`BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY`) and [`scripts/supabase-migration/verify-destination.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/verify-destination.ps1):

### Database Tables (`22 / 22` Inspected & Synchronized — `100% MATCH`)
- **Write-Freeze Verification:** Owner activated Vercel Firewall maintenance rule (`POST /api/analytics/events -> 403`, `POST /api/contact -> 403`, `POST /api/consent -> 403`, `POST /admin -> 403`, while public `GET / -> 200`), and Singapore showed zero new writes (`events_max = 2026-11-29 17:59:38.359425+00`, >9 min quiet window + 60s stability check).
- **Transactional Delta Execution (`sync-delta.ps1 -Execute`):** Inserted missing telemetry inside a single PostgreSQL transaction on Mumbai (`ON CONFLICT DO NOTHING`, preserving IDs, timestamps, FKs, and leaving existing Mumbai rows untouched):
  - `visitors`: `+1` inserted (`400 -> 401`, `100%` match; `3` existing returning-visit `last_seen_at` updates preserved without overwrite per non-overwrite boundary)
  - `visitor_sessions`: `+5` inserted (`503 -> 508`, `100%` match)
  - `visitor_events`: `+25` inserted (`2253 -> 2278`, `100%` match)
- **Rollback Manifest Recorded:** `D:\SupabaseBackups\Afsha-Migration\delta-manifests\delta-manifest-20261129-233925.json`
- **All Other `19 / 22` Tables (`100% MATCH`):** `admin_users` (1), `audit_logs` (9), `blog_posts` (6), `categories` (8), `cms_media` (27), `cms_page_drafts` (12), `cms_pages` (12), `cms_revisions` (15), `cms_sections` (116), `cms_site_setting_drafts` (0), `cms_site_settings` (6), `consent_records` (22), `customers` (4), `leads` (12), `marketing_campaigns` (0), `marketing_subscriptions` (2), `message_logs` (20), `product_images` (162), `products` (18).

### Storage, Auth, Schema & Compatibility
- **Auth:** `auth.users = 1`, `auth.identities = 1` (exact UUID & bcrypt hash parity; `public.is_catalog_admin()` verified `'t'`).
- **Storage:** `4` buckets, `192` objects (`0` objects in `lead-attachments/leads/` drift; all `27` `cms_media` URLs HTTP `200`; `162` product signed URLs OK; `2` private `lead-attachments` blocked publicly).
- **Schema & Security:** `78` indexes, `254` constraints, `23` FKs, `8` app functions, `15` triggers, `30` public RLS policies, `14` storage policies, `530` grants, `4` email templates updated, `.env.local` untouched on Singapore.

---

## 2. Controlled Production Write-Freeze Analysis & Procedure

### Why Phase J1 Stopped Before Executing Writes
Phase J1 requires both:
1. Establishing a controlled production write-freeze before capturing the **final** delta, AND
2. Stopping if a safe write-freeze or conflict-free delta synchronization cannot be guaranteed.

Technical verification shows:
- Production (`https://www.afshacreative.in`) runs on **Vercel** pointing to **Singapore (`gpwpeddtczkxhihapjwi`)**.
- The Next.js repository contains **no runtime maintenance mode or write-freeze feature flag** (`app/api/contact/route.ts`, `app/api/analytics/events/route.ts`, `app/api/consent/route.ts`, `app/api/webhooks/*`, and `app/admin/*` write whenever HTTP requests arrive).
- Phase J1 explicitly prohibits updating Vercel env vars, deploying/redeploying, changing DNS/traffic, or altering Singapore state. Consequently, **a production write-freeze on Singapore cannot be enforced inside Phase J1's boundaries** — new live visitors or leads can still write to Singapore after any capture until production traffic moves away from Singapore.
- Additionally, returning visitors execute `upsert(..., { ignoreDuplicates: false })` on `visitors` (`app/api/analytics/events/route.ts`), which already caused **1 existing visitor row update** (`last_seen_at`) on Singapore that conflicts with Phase J1's *"Do not overwrite existing Mumbai records"* boundary unless timestamps are explicitly excluded or approved for insert-only sync.

### Approved Cutover & Write-Freeze Options
Choose one of the following two procedures before executing [`sync-delta.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/sync-delta.ps1) with `-Execute`:

#### Option A — Strict Maintenance Window Freeze Before Delta Capture (Zero In-Flight Drift)
1. Owner activates a temporary edge block / maintenance rule in Vercel Firewall (blocking `POST /api/contact`, `POST /api/analytics/events`, `POST /api/consent`, `/admin/*`, or returning `503` temporarily) so Singapore stops receiving writes while **not** touching Singapore DB.
2. Verify 60 seconds of zero new rows on Singapore.
3. Run `powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/sync-delta.ps1 -Execute` to apply missing `visitors`, `visitor_sessions`, and `visitor_events` inside a single Mumbai transaction (`ON CONFLICT DO NOTHING`, preserving existing Mumbai rows and all original IDs/timestamps).
4. Proceed to Phase J2 (switch Vercel env vars to Mumbai -> redeploy -> verify), then remove the maintenance rule.

#### Option B — Zero-Downtime Two-Pass Append-Only Sync (Recommended Practical Cutover)
1. **Pass 1 (Pre-Cutover Catch-Up, Now):** Owner explicitly authorizes running `sync-delta.ps1 -Execute` under a `REPEATABLE READ READ ONLY` snapshot (insert-only `ON CONFLICT DO NOTHING` for missing UUIDs; existing `1` returning `visitor.last_seen_at` not overwritten per safety rule).
2. **Phase J2 Cutover:** Update Vercel Production env vars (`NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`) to Mumbai (`fdrnwbfngmtivfsrdrca`) and trigger a Production redeploy. Once active, all new writes route to Mumbai and Singapore receives zero new traffic (natural write-freeze).
3. **Pass 2 (Post-Cutover Micro-Window Catch-Up):** Immediately after Vercel Production deployment completes (~2–5 min window), re-run `compare-databases.ps1` and `sync-delta.ps1 -Execute` (plus targeted catch-up if any lead/consent/attachment was created during the rollout window) so zero events/leads from the rollout window are lost.

---

## 3. Synchronization Script & Execution Design

[`scripts/supabase-migration/sync-delta.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/sync-delta.ps1):
- **Read-Only Source Isolation:** Reads Singapore inside `BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY` so `visitors`, `visitor_sessions`, and `visitor_events` come from one consistent MVCC point-in-time snapshot.
- **Safety Blocks:** Automatically aborts (`SAFETY STOP`) if:
  - Any of the `19` non-telemetry tables (`leads`, `customers`, `consent_records`, `message_logs`, `audit_logs`, CMS/catalog tables) drifted from Mumbai,
  - Any FK target (`customer_id`, `visitor_id`, `session_id`) is missing, or
  - Any extra rows exist on Mumbai that are absent from Singapore.
- **Non-Overwriting Transactional Write (`-Execute`):** Writes a UUID-only rollback manifest JSON (`D:\SupabaseBackups\Afsha-Migration\delta-manifests\delta-manifest-<timestamp>.json`) before running `BEGIN; ... INSERT INTO visitors ... ON CONFLICT DO NOTHING; INSERT INTO visitor_sessions ... ON CONFLICT DO NOTHING; INSERT INTO visitor_events ... ON CONFLICT DO NOTHING; COMMIT;` on Mumbai.

---

## 4. Tested Rollback Procedure

### A. Database Delta Rollback (Scripted & Transaction-Verified)
[`scripts/supabase-migration/rollback-delta.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/rollback-delta.ps1) reverses ONLY the primary keys recorded in the `delta-manifest-<timestamp>.json` file in strict child-to-parent FK order inside one atomic transaction:
```sql
BEGIN;
DELETE FROM public.visitor_events WHERE id = ANY(...);
DELETE FROM public.visitor_sessions WHERE session_id = ANY(...);
DELETE FROM public.visitors WHERE visitor_id = ANY(...);
COMMIT;
```
- **Verification Executed:**
  - `powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/rollback-delta.ps1 -TestRollbackTransaction` passed (`exit 0`: `BEGIN / DELETE 0 x3 / ROLLBACK`).
  - Tested against the **actual live sync manifest** (`delta-manifest-20261129-233925.json`): `powershell -ExecutionPolicy Bypass -File scripts/supabase-migration/rollback-delta.ps1 -ManifestPath "D:\SupabaseBackups\Afsha-Migration\delta-manifests\delta-manifest-20261129-233925.json" -TestRollbackTransaction` passed (`exit 0`: `BEGIN / DELETE 25 / DELETE 5 / DELETE 1 / ROLLBACK`), confirming all `31` newly synchronized rows can be rolled back cleanly in child-to-parent order while leaving Mumbai data intact via `ROLLBACK`.

### B. Full Phase J2 Cutover Rollback (Production App Cutover)
Because Singapore (`gpwpeddtczkxhihapjwi`) is kept intact and unmodified:
1. In Vercel Project Settings -> Environment Variables (Production), restore `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` to Singapore `gpwpeddtczkxhihapjwi` values.
2. Trigger a Production redeploy (or promote the previous Singapore-bound Vercel Production deployment for instant rollback).
3. Verify `https://www.afshacreative.in` health, public pages, and `/api/contact`.
4. Note: Any **new** leads/analytics written exclusively to Mumbai while Mumbai was live can be exported from Mumbai and re-synced back to Singapore using the same MVCC `ON CONFLICT DO NOTHING` pattern before decommissioning.
