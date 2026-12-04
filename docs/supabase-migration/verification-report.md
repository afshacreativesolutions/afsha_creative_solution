# Phase 11 / Phase H–K: Migration Verification Report

**Source Project:** `gpwpeddtczkxhihapjwi` (Singapore, `ap-southeast-1`, untouched)  
**Destination Project:** `fdrnwbfngmtivfsrdrca` (Mumbai, `ap-south-1`)  
**Last Updated:** 2026-11-29 (Phase J1 Completed — Write-Freeze Active & 22/22 Parity Verified; Phase J2 Pending Explicit Approval)

---

## 1. Phase H Verification Results (Completed)

### A. Preflight Checks
- **Mumbai Auth URLs (Management API `GET`):**
  - `site_url`: `"https://www.afshacreative.in"`
  - `uri_allow_list`: `"https://www.afshacreative.in/**,http://localhost:3000/**,http://127.0.0.1:3000/**"`
- **Auth User & Identity Integrity:** `auth.users = 1` (`dceab8d5-d6f8-4ed2-a3a1-840fdf562641`, `$2a$` hash preserved), `auth.identities = 1` (`provider = 'email'`).
- **Phase C Backup Integrity (`verify-backup.ps1`):** `210 / 210` SHA-256 checksums passed (`exit 0`).

### B. Email Templates Updated (4 Files)
Replaced `https://gpwpeddtczkxhihapjwi.supabase.co/storage/v1/object/public/product-images/brand/afsha-logo.png` with `https://www.afshacreative.in/email/afsha-logo.png` (`HTTP 200`, `image/png`, `94,139` B):
- [`email-templates/brand-update.html`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/email-templates/brand-update.html)
- [`email-templates/enquiry-received.html`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/email-templates/enquiry-received.html)
- [`email-templates/new-product.html`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/email-templates/new-product.html)
- [`email-templates/special-offer.html`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/email-templates/special-offer.html)

### C. Transactional CMS URL Rewrite on Mumbai (`fdrnwbfngmtivfsrdrca`)
Replaced `https://gpwpeddtczkxhihapjwi.supabase.co/storage/` with `https://fdrnwbfngmtivfsrdrca.supabase.co/storage/` inside a single `BEGIN; ... COMMIT;` transaction:
- `public.cms_media.public_url`: **27** rows updated (of 27 total)
- `public.cms_sections.content`: **20** rows updated (of 116 total)
- `public.cms_site_settings.setting_value`: **1** row updated (of 6 total)
- `public.cms_revisions.revision_data`: **11** rows updated (of 15 total)
- Remaining `gpwpeddtczkxhihapjwi` references across all CMS, blog, and product tables on Mumbai: **0**.
- Singapore `gpwpeddtczkxhihapjwi` verified untouched (`27` `cms_media` rows still reference Singapore).

### D. Application Compatibility & Live Mumbai Media Checks
- **Repo Scan:** `0` occurrences of `gpwpeddtczkxhihapjwi` in `app/`, `lib/`, `components/`, `utils/`, `email-templates/`, `next.config.ts`, `proxy.ts` (only expected source-validation references in `scripts/supabase-migration/*.ps1`).
- **Next.js Image & Client Compatibility:** `next.config.ts` (`hostname: "*.supabase.co"`), `components/Card.tsx`, `components/cms/CmsImage.tsx`, `lib/cms/media.ts`, and `lib/supabase/*` require zero code changes.
- **Mumbai Public CMS Media Check:** **27 / 27** `cms_media.public_url` URLs returned **`HTTP 200`** via HTTPS `HEAD`.
- **Mumbai Product Image Object & Signed URL Check:** `0` missing objects across all `162` `product_images` rows; `anon` `createSignedUrls()` succeeded for all **`162 / 162`** published product image paths and sample signed URL returned **`HTTP 200`**.
- **Private Lead Attachments Check:** `2 / 2` `leads` rows with `attachment_path` matched `storage.objects` (`0` missing); public URL endpoint and `anon` downloads verified **blocked** (`2 / 2`).
- **Database & Storage Parity (`compare-databases.ps1`):** `22` tables, all `22` row counts, `78` indexes, `254` constraints, `23` FKs, `8` app functions, `15` triggers, `30` public RLS policies, `14` Storage policies, `1` Auth user/identity, `4` buckets, `192` Storage objects — **100% MATCH**.

### E. Static Code Checks
- `npm run lint`: **0 errors** (7 pre-existing warnings in unrelated files).
- `npx tsc --noEmit --incremental false`: **0 errors** (`exit 0`).

---

## 2. Phase I Verification Results (Completed)

Phase I ran complete local and integration testing against the **Mumbai destination (`fdrnwbfngmtivfsrdrca`)** while keeping **Singapore (`gpwpeddtczkxhihapjwi`)**, `.env.local`, Vercel environment variables, and production traffic completely untouched.

### A. Automated Test Suites (`package.json`)
All six test scripts were inspected prior to execution and confirmed to be pure local unit/static suites performing zero database or Storage writes:
- `npm run test:intelligence` (`scripts/test-intelligence-system.mjs`): **5 / 5 passed** (`exit 0`)
- `npm run test:cms` (`scripts/test-cms-system.mjs`): **9 / 9 passed** (`exit 0`)
- `npm run test:leads` (`scripts/test-lead-capture.mjs`): **6 / 6 passed** (`exit 0`)
- `npm run test:admin` (`scripts/test-admin-ux.mjs`): **5 / 5 passed** (`exit 0`)
- `npm run test:seo` (`scripts/test-og-and-seo.mjs`): **7 / 7 passed** (`exit 0`)
- `npm run test:whatsapp` (`scripts/test-whatsapp-and-og.mjs`): **9 / 9 passed** (`exit 0`)
- **Total:** **41 / 41 automated checks passed**

### B. Production Build Against Mumbai (`npm run build`)
Executed `next build` with Mumbai environment variables injected solely into the child process (`NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` set to Mumbai; `.env.local` unchanged):
- **Result:** **Passed (`exit 0`)**
- Compiled in `17.2s`, TypeScript check finished in `20.0s`, `40 / 40` static pages generated in `3.2s`
- **Notes:** 2 pre-existing Turbopack dynamic-path warnings in `lib/og-image-loader.ts` (unrelated to migration)

### C. Destination Verification (`scripts/supabase-migration/verify-destination.ps1`)
- **Result:** **Passed (`exit 0`)** — *"All Mumbai destination verification checks PASSED!"*
- Verified schema/object parity across `22` tables, `78` indexes, `254` constraints, `23` FKs, `8` app functions, `15` triggers, `30` public RLS policies, `14` Storage policies, `530` table grants, `1` Auth user/identity, `4` buckets, `192` Storage objects.
- Confirmed `public.is_catalog_admin()` returns `'t'` for the migrated admin UUID, `anon` RLS blocks sensitive tables (`leads`, `customers`, `admin_users`, `audit_logs`, `cms_page_drafts`, `cms_media`), `27 / 27` Mumbai CMS URLs return `HTTP 200`, `162` published product image signed URLs succeed, `2` private `lead-attachments` objects remain blocked publicly, `uri_allow_list` and `site_url` match production requirements, and all `4` email templates serve the public logo (`HTTP 200`).
- **Expected Live Source Traffic Drift:** `compare-databases.ps1` flagged minor row growth on Singapore since Phase C backup (`20261129-175724`): `visitors` (`401` vs `400`), `visitor_sessions` (`506` vs `503`), and `visitor_events` (`2268` vs `2253`). All other 19 tables matched 100%, confirming a final Phase J delta sync is required before production cutover.

### D. Live Local Server & API Integration Smoke Tests (`http://127.0.0.1:3099`)
Started `next start -p 3099 -H 127.0.0.1` against Mumbai and tested:
- **Public & Dynamic Routes (`17 / 17` -> `HTTP 200`):** `/`, `/products`, `/categories`, `/categories/gates`, `/gallery`, `/services`, `/about`, `/contact`, `/faq`, `/blog`, `/locations/metal-gate-manufacturers-moradabad`, `/locations/iron-railing-manufacturers-moradabad`, `/sitemap.xml`, `/robots.txt`, `/opengraph-image`, `/products/decorative-steel-door` (verified Mumbai signed image URLs + OG `HTTP 200`), and `/blog/modern-main-gate-designs-for-indian-homes`. Zero occurrences of Singapore project ref (`gpwpeddtczkxhihapjwi`) or `service_role` key leakage in any response.
- **Admin Guards & Auth Configuration:** Unauthenticated `/admin`, `/admin/leads`, `/admin/products`, `/admin/content` returned `200` streaming redirect to `/admin/login` with zero dashboard data; `/admin/login` returned `200` with Supabase configured; `/api/admin/media` and `/api/cms/preview` returned `401`; Mumbai GoTrue endpoint rejected invalid credentials cleanly (`Invalid login credentials`).
- **Isolated API Flows & Email Integration:** `POST /api/consent -> 200`, `POST /api/analytics/events -> 200`, and `POST /api/contact -> 200` (synthetic `[MIGRATION TEST]` enquiry with valid 1x1 PNG attachment, `ref=AF-MX20WUS6-36AD`). Verified private `lead-attachments` object blocked for `anon`, accessible via `service_role` signed URL (`HEAD 200`), and notification email logged in `message_logs` (`provider="resend"`, `status="sent"`).
- **Cleanup & Server Logs:** All synthetic test database rows (`leads`, `customers`, `message_logs`, `audit_logs`, `visitors`, `visitor_sessions`, `visitor_events`, `consent_records`) and the temporary attachment were deleted cleanly. Post-test verification confirmed Mumbai matches pre-test counts (`leads=12`, `customers=4`, `visitors=400`, `visitor_sessions=503`, `visitor_events=2253`, `consent_records=22`, `message_logs=20`, `audit_logs=9`, `auth_users=1`) and Next.js server `stderr` had **0 errors**.

### E. Caveats & Pre-Cutover Notes
- **Real Admin Password Interactive Sign-In:** Interactive `/admin/login` sign-in with the real admin password was not executed automatically because the admin password is never collected or stored. Automated checks confirmed `$2a$` bcrypt hash preservation, `auth.users`/`auth.identities` integrity, `public.is_catalog_admin()` (`t`), `/admin/login` rendering, and GoTrue rejection of invalid credentials.
- **Untouched Environment Safety:** `.env.local` remains untouched on Singapore; `git status` confirms only migration scripts/docs and the 4 Phase H email templates were touched.

---

## 3. Phase J1 Final Delta Synchronization & Readiness Verification (Completed)

Phase J1 executed cleanly under **Option A (Vercel Firewall Production Write-Freeze)** with Singapore (`gpwpeddtczkxhihapjwi`), `.env.local`, Vercel env vars, and deployments untouched. Full cutover and rollback documentation is recorded in [`docs/supabase-migration/cutover-and-rollback-plan.md`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/docs/supabase-migration/cutover-and-rollback-plan.md).

### A. Production Write-Freeze & Snapshot Checks
- **Vercel Firewall Write-Freeze Verified Live:** `POST /api/analytics/events -> 403`, `POST /api/contact -> 403`, `POST /api/consent -> 403`, `POST /admin -> 403`, while public `GET / -> 200`.
- **Singapore Quiet Window Confirmed:** Latest Singapore event timestamp (`2026-11-29 17:59:38.359425+00`, >9 minutes before sync + re-checked during freeze) showed zero new writes during the freeze window.

### B. Transactional Delta Sync & Rollback Verification
- **Sync Execution ([`sync-delta.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/sync-delta.ps1) `-Execute`):**
  - Read Singapore inside `BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY`.
  - Inserted missing telemetry inside a single Mumbai transaction (`ON CONFLICT DO NOTHING`, preserving IDs, timestamps, FKs, and all existing Mumbai rows without overwrite): `visitors` `+1` (`400 -> 401`, preserving `3` existing `last_seen_at` rows untouched), `visitor_sessions` `+5` (`503 -> 508`), `visitor_events` `+25` (`2253 -> 2278`).
  - Saved UUID-only rollback manifest: `D:\SupabaseBackups\Afsha-Migration\delta-manifests\delta-manifest-20261129-233925.json`.
- **Tested Rollback ([`rollback-delta.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/rollback-delta.ps1)):**
  - Verified against the live manifest via `-TestRollbackTransaction`: **`BEGIN / DELETE 25 / DELETE 5 / DELETE 1 / ROLLBACK`** (`exit 0`), proving clean child-to-parent rollback capability with zero changes persisted.

### C. Post-Sync Destination Readiness (`verify-destination.ps1`)
- **Result:** **Passed (`exit 0`)** — *"All public schema objects, row counts, and Auth records match!"* & *"All Mumbai destination verification checks PASSED!"*
- **`22 / 22` Public Tables:** **100% Row-Count Parity (`Diff = 0` on all 22 tables)** including `visitors = 401`, `visitor_sessions = 508`, `visitor_events = 2278`, `leads = 12`, `customers = 4`, `consent_records = 22`, `message_logs = 20`, `audit_logs = 9`, `cms_*`, `products`, `product_images`, `categories`, `blog_posts`, `admin_users`.
- **Auth, Storage, Constraints & Security:** `auth.users = 1`, `auth.identities = 1`, `storage.buckets = 4`, `storage.objects = 192`, `indexes = 78`, `constraints = 254`, `fks = 23`, `app_functions = 8`, `triggers = 15`, `public_policies = 30`, `storage_policies = 14`, `public_table_grants = 530`, `public.is_catalog_admin() = 't'`, `27 / 27` CMS URLs HTTP `200`, `162` product signed URLs OK, `2` private `lead-attachments` blocked publicly, `4` email templates HTTP `200`.

---

## 4. Pending Cutover & Benchmark (Phases J2–K — Awaiting Explicit Approval)

- **Vercel Firewall Reminder:** Keep the temporary `Migration Write Freeze (Temp)` firewall rule **active** until right after **Phase J2** deploys Vercel Production with Mumbai credentials and verifies health, then disable/remove the firewall rule cleanly.
- **Phase J2 (Cutover & Vercel Deployment):** Update Vercel Production env vars (`NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`) to Mumbai (`fdrnwbfngmtivfsrdrca`), trigger Production redeploy on `https://www.afshacreative.in`, remove the temporary Firewall freeze rule, and verify live production routes.
- **Phase K (Production Verification & Benchmark):** Live production checks and Singapore vs. Mumbai performance benchmark (`performance-report.md`).
