# Phase 1 / Phase A: Repository & Architecture Audit Report

**Project:** Afsha Creative Solutions (`https://www.afshacreative.in`)  
**Migration Scope:** Supabase Singapore (`ap-southeast-1`, ref `gpwpeddtczkxhihapjwi`) → Supabase Mumbai (`ap-south-1`, ref `fdrnwbfngmtivfsrdrca`)  
**Audit Date:** 2026-11-29  
**Status:** Read-only repository inspection completed. No database, storage, Vercel, or production code modifications performed.

---

## 1. Current Architecture

Afsha Creative Solutions is a **Next.js 16.3.5 (App Router)** TypeScript application using **React 19.2.8**, **Tailwind CSS v4**, and **Supabase** (PostgreSQL, Auth, Storage) hosted on **Vercel**.

### Key Architectural Characteristics
- **Server-Only Supabase Access:** All Supabase database, Auth, and Storage calls execute exclusively on the server (`Server Components`, `Server Actions`, `Route Handlers`, and `proxy.ts`). **Zero** client components (`"use client"`) import `@supabase/supabase-js`, `@supabase/ssr`, or `@/lib/supabase/*`.
- **Next.js 16 Proxy Auth Refresh:** Uses [`proxy.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/proxy.ts) (Next.js 16 replacement for `middleware.ts`) delegating to `refreshSupabaseSession` in [`lib/supabase/proxy.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/lib/supabase/proxy.ts). It fast-paths requests without `sb-*-auth-token` cookies and refreshes Supabase sessions via `supabase.auth.getUser()` when cookies are present.
- **Caching & Revalidation:** Public catalog (`lib/catalog.ts`) and CMS queries (`lib/cms/queries.ts`) use `unstable_cache` (300s TTL + cache tags `products`, `categories`, `blog_posts`, `cms-pages`, `cms-page:<slug>`, `cms-site-settings`) paired with Next.js 16 `updateTag` / `revalidateTag` / `revalidatePath` in admin Server Actions.
- **Graceful Fallbacks:** Public CMS pages and categories fall back to built-in seed data (`lib/cms/seed-data.ts`, `DEFAULT_CATEGORIES`, `STATIC_BLOG_POSTS`) if Supabase is unconfigured or tables are empty.
- **In-Memory Signed URL & Session Caches:**
  - `lib/admin-auth.ts`: Caches verified admin sessions in-memory (`adminSessionCache`, 60s TTL) keyed by `sb-*-auth-token` cookie values.
  - `lib/catalog.ts`: Caches Storage signed URLs (`signedUrlCache`, `blogSignedUrlCache`, 6-day cache for 7-day signed URLs).
- **CI/CD & Hosting:** Deployed on Vercel (`@vercel/analytics` installed). No `vercel.json` or `.github/workflows/` exist in the repository.

---

## 2. Supabase Integration Points

### Supabase Client Modules (`lib/supabase/`)
| File | Client Type | Usage | Notes |
| --- | --- | --- | --- |
| [`lib/supabase/env.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/lib/supabase/env.ts) | Config helper | Reads `NEXT_PUBLIC_SUPABASE_URL` & `NEXT_PUBLIC_SUPABASE_ANON_KEY` | Does not use `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` |
| [`lib/supabase/public.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/lib/supabase/public.ts) | Singleton anon `@supabase/supabase-js` | Public cached reads (`lib/catalog.ts`, `lib/cms/queries.ts`) | `persistSession: false` |
| [`lib/supabase/server.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/lib/supabase/server.ts) | Per-request SSR `@supabase/ssr` | Admin auth (`lib/admin-auth.ts`), admin CRUD, draft CMS reads | Cookie-backed via `next/headers` |
| [`lib/supabase/service.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/lib/supabase/service.ts) | Singleton `service_role` `@supabase/supabase-js` | `/api/contact`, `/api/analytics/events`, `/api/consent`, `/api/webhooks/*`, `app/admin/leads/actions.ts`, `lib/email.ts`, `lib/whatsapp-cloud.ts` | Marked `import "server-only"`; bypasses RLS |
| [`lib/supabase/proxy.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/lib/supabase/proxy.ts) | Request SSR `@supabase/ssr` | Session refresh in `proxy.ts` | Only runs when `sb-*-auth-token` cookie exists |

### API Routes & Server Actions Using Supabase
- **Admin Auth & Catalog Actions:** [`app/admin/actions.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/admin/actions.ts) (`signIn`, `signOut`, `saveProduct`, `deleteProduct`, `saveCategory`, `setCategoryActive`, `saveBlogPost`, `deleteBlogPost`)
- **Admin CMS Actions:** [`app/admin/content/actions.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/admin/content/actions.ts) (page drafts, publish, unpublish, revisions, site settings, CMS seed)
- **Admin CRM Actions:** [`app/admin/leads/actions.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/admin/leads/actions.ts) (`updateLeadStatus`, `updateCustomerStage` + `audit_logs`)
- **Admin Uploads & Media:**
  - [`app/api/admin/upload/route.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/api/admin/upload/route.ts) (`product-images`, `blog-images`)
  - [`app/api/admin/media/route.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/api/admin/media/route.ts) (`cms-media` + `cms_media` table)
  - [`app/api/admin/media/[id]/route.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/api/admin/media/%5Bid%5D/route.ts) (update/delete `cms_media` after `is_cms_media_referenced` RPC check)
- **CMS Draft Preview:** [`app/api/cms/preview/route.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/api/cms/preview/route.ts)
- **Lead Intake:** [`app/api/contact/route.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/api/contact/route.ts) (rate limit via `audit_logs`, uploads to `lead-attachments`, upserts `customers`, updates `visitors`, inserts `leads`, upserts `marketing_subscriptions`, sends Resend emails & WhatsApp Cloud notifications)
- **Analytics & Consent:** [`app/api/analytics/events/route.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/api/analytics/events/route.ts), [`app/api/consent/route.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/api/consent/route.ts)
- **External Webhooks (Inbound to Next.js):** [`app/api/webhooks/resend/route.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/api/webhooks/resend/route.ts), [`app/api/webhooks/whatsapp/route.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/api/webhooks/whatsapp/route.ts)

### Supabase Features Not Used in Repository
- **Edge Functions:** None in repository (`supabase/functions/` absent). Must still verify live Singapore project in Phase B.
- **Realtime Channels:** None used in application code.
- **Database Webhooks / pg_cron:** None defined in repository migrations. Must verify live Singapore project in Phase B.
- **Local Supabase CLI Config:** `supabase/config.toml` does not exist in the repository.

---

## 3. Existing Migration Files

Six SQL migration files exist under `supabase/migrations/`:

1. [`202611240001_catalog_and_admin.sql`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/supabase/migrations/202611240001_catalog_and_admin.sql) — `pgcrypto`, `categories`, `admin_users`, `products`, `product_images`, `set_updated_at()`, `is_catalog_admin()`, `replace_product_images()`, RLS, `product-images` bucket, starter categories.
2. [`202611240002_service_role_catalog_grants.sql`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/supabase/migrations/202611240002_service_role_catalog_grants.sql) — Explicit `service_role` table grants on `categories`, `products`, `product_images`.
3. [`202611240003_seo_blog_and_product_fields.sql`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/supabase/migrations/202611240003_seo_blog_and_product_fields.sql) — SEO columns on `products`, `blog_posts` table + RLS, `blog-images` bucket + policies.
4. [`202611250001_customer_intelligence_and_crm.sql`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/supabase/migrations/202611250001_customer_intelligence_and_crm.sql) — `customers`, `visitors`, `visitor_sessions`, `visitor_events`, `leads`, `consent_records`, `marketing_subscriptions`, `marketing_campaigns`, `message_logs`, `audit_logs`, `handle_updated_at()`, RLS, grants.
5. [`202611260001_cms_and_media.sql`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/supabase/migrations/202611260001_cms_and_media.sql) — `cms_pages`, `cms_page_drafts`, `cms_sections`, `cms_media`, `cms_revisions`, `cms_site_settings`, `cms_site_setting_drafts`, `cms-media` public bucket, atomic RPCs (`save_cms_page_draft`, `publish_cms_page`, `unpublish_cms_page`, `is_cms_media_referenced`).
6. [`202611260002_lead_capture_enhancements.sql`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/supabase/migrations/202611260002_lead_capture_enhancements.sql) — Additive columns on `leads` (`city`, `product_slug`, `page_url`, `utm_*`, `attachment_path`, `attachment_name`), updated `leads_source_check`, private `lead-attachments` bucket + admin policies.

*(Note: `SUPABASE_SETUP.md` and `docs/` indicate these migrations were originally applied manually via Supabase SQL Editor, so `supabase_migrations.schema_migrations` on the live Singapore database may be empty or partially populated — to be verified in Phase B.)*

---

## 4. Database Tables, Functions, Triggers & Relationships (From Repository Migrations)

### Application Tables in `public` (21 Tables)
| Domain | Table | Key Relationships (Foreign Keys) |
| --- | --- | --- |
| **Auth / RBAC** | `public.admin_users` | `user_id` → `auth.users(id) ON DELETE CASCADE` |
| **Catalog** | `public.categories` | Referenced by `products` |
| **Catalog** | `public.products` | `category_id` → `categories(id) ON DELETE RESTRICT` |
| **Catalog** | `public.product_images` | `product_id` → `products(id) ON DELETE CASCADE` |
| **Blog** | `public.blog_posts` | Standalone |
| **CRM / Tracking** | `public.customers` | Referenced by `visitors`, `leads`, `marketing_subscriptions`, `message_logs` |
| **CRM / Tracking** | `public.visitors` | `customer_id` → `customers(id) ON DELETE SET NULL` |
| **CRM / Tracking** | `public.visitor_sessions` | `visitor_id` → `visitors(visitor_id) ON DELETE CASCADE` |
| **CRM / Tracking** | `public.visitor_events` | `visitor_id` → `visitors(visitor_id) ON DELETE CASCADE`, `session_id` → `visitor_sessions(session_id) ON DELETE SET NULL` |
| **CRM / Tracking** | `public.leads` | `customer_id` → `customers(id) ON DELETE CASCADE`, `visitor_id` → `visitors(visitor_id) ON DELETE SET NULL`, `session_id` → `visitor_sessions(session_id) ON DELETE SET NULL`, `product_id` → `products(id) ON DELETE SET NULL` |
| **Compliance** | `public.consent_records` | Logical `visitor_id` (no FK) |
| **Marketing** | `public.marketing_subscriptions` | `customer_id` → `customers(id) ON DELETE CASCADE` |
| **Marketing** | `public.marketing_campaigns` | Referenced by `message_logs` |
| **Messaging** | `public.message_logs` | `campaign_id` → `marketing_campaigns(id) ON DELETE SET NULL`, `lead_id` → `leads(id) ON DELETE SET NULL`, `customer_id` → `customers(id) ON DELETE SET NULL` |
| **Security** | `public.audit_logs` | Logical `user_id` (no FK) |
| **CMS** | `public.cms_pages` | Referenced by `cms_page_drafts`, `cms_sections`, `cms_revisions` |
| **CMS** | `public.cms_page_drafts` | `page_id` → `cms_pages(id) ON DELETE CASCADE`, `updated_by` → `auth.users(id) ON DELETE SET NULL` |
| **CMS** | `public.cms_sections` | `page_id` → `cms_pages(id) ON DELETE CASCADE` |
| **CMS** | `public.cms_media` | `uploaded_by` → `auth.users(id) ON DELETE SET NULL` |
| **CMS** | `public.cms_revisions` | `page_id` → `cms_pages(id) ON DELETE CASCADE`, `created_by` → `auth.users(id) ON DELETE SET NULL` |
| **CMS** | `public.cms_site_settings` | Referenced by `cms_site_setting_drafts` |
| **CMS** | `public.cms_site_setting_drafts` | `setting_key` → `cms_site_settings(setting_key) ON DELETE CASCADE`, `updated_by` → `auth.users(id) ON DELETE SET NULL` |

*(Wait: counting the rows above gives 22 tables: `admin_users`, `categories`, `products`, `product_images`, `blog_posts`, `customers`, `visitors`, `visitor_sessions`, `visitor_events`, `leads`, `consent_records`, `marketing_subscriptions`, `marketing_campaigns`, `message_logs`, `audit_logs`, `cms_pages`, `cms_page_drafts`, `cms_sections`, `cms_media`, `cms_revisions`, `cms_site_settings`, `cms_site_setting_drafts` = **22 tables**.)*

### Custom Functions (8) & Triggers (15)
- **Extensions:** `pgcrypto` (used for `gen_random_uuid()`).
- **Functions (`public`):**
  - `set_updated_at()`, `handle_updated_at()`
  - `is_catalog_admin()` (`SECURITY DEFINER`, reads `admin_users` where `user_id = (select auth.uid())`)
  - `replace_product_images(uuid, jsonb)` (`SECURITY DEFINER`)
  - `save_cms_page_draft(uuid, jsonb, jsonb)` (`SECURITY DEFINER`)
  - `publish_cms_page(uuid, text)` (`SECURITY DEFINER`)
  - `unpublish_cms_page(uuid)` (`SECURITY DEFINER`)
  - `is_cms_media_referenced(text)` (`SECURITY DEFINER`)
- **Triggers:** 15 `BEFORE UPDATE` triggers calling `set_updated_at()` or `handle_updated_at()`.

---

## 5. Storage Buckets (Defined in Migrations)

| Bucket ID | Visibility | Max Size | Allowed MIME Types | URL Pattern Used in App |
| --- | --- | --- | --- | --- |
| `product-images` | **Private** (`public = false`) | 8 MB (`8388608`) | `jpeg`, `png`, `webp`, `avif` | Relative `storage_path` + server-side `createSignedUrls(..., 7 days)` |
| `blog-images` | **Private** (`public = false`) | 8 MB (`8388608`) | `jpeg`, `png`, `webp`, `avif` | Relative `storage_path` + server-side `createSignedUrl(..., 7 days)` |
| `cms-media` | **Public** (`public = true`) | 8 MB (`8388608`) | `jpeg`, `png`, `webp`, `avif` | **Full public URL stored in DB** (`https://<ref>.supabase.co/storage/v1/object/public/cms-media/...`) |
| `lead-attachments` | **Private** (`public = false`) | 5 MB (`5242880`) | `jpeg`, `png`, `webp`, `avif` | Relative `attachment_path` + server-side `createSignedUrl(..., 600s / 7d)` |

---

## 6. Auth Configuration

- **Admin Auth Flow:** Email + password sign-in via `supabase.auth.signInWithPassword` in [`app/admin/actions.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/app/admin/actions.ts), authorized against `public.admin_users` (`role in ('admin', 'editor')`).
- **No Public Sign-Up:** There is no public customer login or sign-up route; `auth.users` holds administrator/editor accounts (and any invited users).
- **Auth UUID Foreign Keys:** `public.admin_users.user_id`, `cms_page_drafts.updated_by`, `cms_media.uploaded_by`, `cms_revisions.created_by`, and `cms_site_setting_drafts.updated_by` all reference `auth.users(id)`. **Preserving exact `auth.users.id` UUIDs during migration is mandatory** to maintain admin access and audit/ownership integrity.

---

## 7. Environment Variables Required

### Currently Referenced in Application Code (`process.env.*`)
- **Supabase:**
  - `NEXT_PUBLIC_SUPABASE_URL`
  - `NEXT_PUBLIC_SUPABASE_ANON_KEY`
  - `SUPABASE_SERVICE_ROLE_KEY` (server-only)
- **Site & Security:**
  - `NEXT_PUBLIC_SITE_URL` (`https://www.afshacreative.in`)
  - `COOKIE_SECRET` (optional fallback `"afsha-salt-2026"` in code; `.env.example` sets production salt)
- **Email (Resend):**
  - `RESEND_API_KEY`, `CONTACT_FROM_EMAIL`, `CONTACT_TO_EMAIL`
- **WhatsApp Cloud API:**
  - `WHATSAPP_PHONE_NUMBER_ID`, `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_WEBHOOK_VERIFY_TOKEN`, `INTERNAL_NOTIFICATION_PHONE`
- **Analytics & Maps:**
  - `NEXT_PUBLIC_GA_MEASUREMENT_ID`, `NEXT_PUBLIC_GTM_ID`, `NEXT_PUBLIC_META_PIXEL_ID`, `NEXT_PUBLIC_GOOGLE_ADS_ID`, `NEXT_PUBLIC_GOOGLE_MAPS_API_KEY` (in `.env`)

*(Note: Local `.env.local` currently defines the Supabase, Resend, site URL, GA, GTM, and Meta Pixel keys, and points to project ref `gpwpeddtczkxhihapjwi`.)*

---

## 8. Identified Risks & Hardcoded References

1. **CRITICAL — Hardcoded Singapore Project URL in Email Templates:**
   Four HTML email templates contain hardcoded `https://gpwpeddtczkxhihapjwi.supabase.co/storage/v1/object/public/product-images/brand/afsha-logo.png`:
   - [`email-templates/brand-update.html`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/email-templates/brand-update.html#L8)
   - [`email-templates/enquiry-received.html`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/email-templates/enquiry-received.html#L8)
   - [`email-templates/new-product.html`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/email-templates/new-product.html#L8)
   - [`email-templates/special-offer.html`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/email-templates/special-offer.html#L8)
   - *Additional finding (verified via live Storage API in Phase B):* `brand/afsha-logo.png` (`94,139` bytes, `image/png`) exists in Singapore's `product-images` bucket (`public: false`). Because `product-images` is private, `/object/public/product-images/brand/afsha-logo.png` cannot be read publicly unless a custom policy exists; [`public/email/afsha-logo.png`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/public/email/afsha-logo.png) is already committed in Next.js.
2. **CRITICAL — Persisted Singapore URLs in CMS Database Records:**
   `deriveCmsMediaPublicUrl()` in [`lib/cms/media.ts`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/lib/cms/media.ts#L65-L95) persists full `https://gpwpeddtczkxhihapjwi.supabase.co/storage/v1/object/public/cms-media/...` strings into the database. Live Singapore inspection confirmed:
   - `public.cms_media.public_url` (`27 / 27` rows contain the old host)
   - `public.cms_sections.content` (`20 / 116` rows contain the old host)
   - `public.cms_pages.og_image` & `public.cms_page_drafts.og_image` (`0 / 12` rows currently)
   - `public.cms_site_settings.setting_value` (`1 / 6` rows) & `public.cms_site_setting_drafts.draft_value` (`0 / 0` rows)
   - `public.cms_revisions.revision_data` (`11 / 15` rows contain the old host)
   Because `resolveCmsImageSrc()` prefers `ref.url` when `ref.url.startsWith("http")`, **simply changing `.env` will leave CMS images pointing at Singapore** until those URLs in Mumbai Postgres are rewritten to the Mumbai project domain.
3. **Auth UUID & Password Hash Preservation:**
   `admin_users` and CMS audit columns reference `auth.users(id)`. Standard `pg_dump` of `public` alone will fail foreign keys or orphan admins unless `auth.users` + `auth.identities` (with matching UUIDs and password hashes) are migrated first.
4. **In-Memory Caches During Cutover:**
   `lib/admin-auth.ts` (`adminSessionCache`, 60s), `lib/catalog.ts` (`signedUrlCache`, 6 days), and `unstable_cache` (300s) cache data/URLs in Vercel function memory/data cache. A fresh Vercel deployment on cutover clears these caches cleanly, and `sb-<singapore-ref>-auth-token` cookies will be superseded by `sb-<mumbai-ref>-auth-token` (admins will re-login once after cutover).
5. **Migration Tooling Status:**
   `supabase` CLI (`3.4.0`) and PostgreSQL 17 client tools (`pg_dump`, `pg_restore`, `psql` `17.12`) are installed in `%LOCALAPPDATA%\Programs` and added to User `PATH`, matching both projects' PostgreSQL `17.12` engine. **Docker Desktop** is deferred per owner instruction.
6. **Live Write Activity During Migration:**
   Lead submissions (`/api/contact`), analytics (`/api/analytics/events`), consent (`/api/consent`), and webhooks (`/api/webhooks/*`) write continuously to `public` tables and `lead-attachments`. A brief write-freeze and final incremental delta-sync window is required before Vercel cutover.
7. **Generated Auth Columns & Platform Event Trigger:**
   Phase B `psql` inspection confirmed both Source and Destination run PostgreSQL `17.12` and GoTrue `85` (`20261116120000`), with generated columns `auth.users.confirmed_at` and `auth.identities.email` (`is_generated = 'ALWAYS'`) that must be omitted during Phase E Auth `INSERT`s. Source also contains Supabase's platform helper `public.rls_auto_enable()` (`ensure_rls` event trigger), which is not needed on Destination because all 22 tables enable RLS explicitly.

---

## 9. Recommended Migration Strategy & Inventory Plan

### Recommended Strategy
1. **Live Inspection First (Phase B):** Inspect both Singapore (`gpwpeddtczkxhihapjwi`) and Mumbai projects read-only to capture exact Postgres versions, GoTrue (`auth`) schema versions, live extensions, live tables/rows/buckets (including any schema drift vs. the 6 repo migrations), and any Edge Functions / DB webhooks / cron jobs.
2. **Structured Backup (Phase C):** Create `D:\SupabaseBackups\Afsha-Migration\` with timestamped `pg_dump` backups (schema + data for `public`, compatible Auth export, Storage object downloads, and SHA-256 checksums).
3. **Database & Auth Restoration (Phases D & E):**
   - Preserve Mumbai's Supabase-managed schemas (`auth`, `storage`, `realtime`, `supabase_functions`, `extensions`, etc.) — **never** blindly overwrite them.
   - Migrate `auth.users` and `auth.identities` (using GoTrue-version-verified SQL/Admin API strategy preserving UUIDs and bcrypt/argon2 password hashes).
   - Restore `public` schema, functions, triggers, RLS policies, grants, data, and sequence `setval()` states.
   - Rewrite persisted Singapore `cms-media` URLs in Mumbai's CMS tables to the Mumbai URL.
4. **Storage Transfer (Phase F):** Recreate all buckets with exact `public`, `file_size_limit`, and `allowed_mime_types` settings, transfer all actual binary objects from Singapore to Mumbai, and verify counts, byte sizes, MIME types, and private access controls.
5. **Service Config & App Compatibility (Phases G & H):** Reconfigure Mumbai Auth settings/redirect URLs, update hardcoded URLs in `email-templates/*.html`, test locally against Mumbai (`npm run lint`, `npx tsc --noEmit`, `npm run build`, all `test:*` scripts, and live E2E checks), then perform a controlled Vercel env cutover + verification (Phases I–K).

### Phase B Migration Inventory Plan
When approved to proceed to Phase B, we will inventory:
1. **Database:** All non-system schemas, tables, row counts, views, sequences, indexes, constraints, FKs, functions, triggers, extensions, RLS policies, table/function grants, enums/types, publications, and `supabase_migrations.schema_migrations`.
2. **Auth:** `auth.schema_migrations` version comparison (Singapore vs. Mumbai), `auth.users` count/providers/MFA/confirmation state (without exposing PII/passwords in reports), `auth.identities`, and `public.admin_users` mapping.
3. **Storage:** Live `storage.buckets` configuration, `storage.objects` counts & total bytes per bucket, `storage.objects` RLS policies, and verification of `product-images/brand/afsha-logo.png`.
4. **Platform Config:** Auth redirect URLs, email/SMTP settings, Edge Functions, webhooks, and scheduled jobs.

---

## 10. Exact Prerequisites Needed Before Phase B / C

To run read-only inspection, backups, and migration scripts cleanly on Windows PowerShell, the following prerequisites are needed:

1. **PostgreSQL Client Tools (`pg_dump`, `pg_restore`, `psql`)** — matching or newer than the live Supabase PostgreSQL major version (typically PG 15 or PG 17; e.g., via PostgreSQL Windows installer or `winget install PostgreSQL.PostgreSQL`).
2. **Supabase CLI** — either via `winget install Supabase.CLI` / Scoop (`scoop install supabase`) or `npx supabase` (note: local `supabase db dump` also requires **Docker Desktop** if used, whereas direct `pg_dump` / `psql` via Supabase direct/session pooler connection string works without Docker).
3. **Destination Mumbai Project Details** (to be provided/stored locally in environment variables, **not** pasted as secrets in chat):
   - Mumbai **Project Reference ID** (e.g., 20-char ref) and confirmation of region `ap-south-1`.
   - Local environment / PowerShell variables (kept strictly local, never committed):
     - Source (`gpwpeddtczkxhihapjwi`) DB connection string / password, anon key, service role key (already in `.env.local` for API/Storage; DB password needed for `pg_dump`).
     - Destination (Mumbai) DB connection string / password, project URL, anon key, service role key.
     - Optional: `SUPABASE_ACCESS_TOKEN` in local PowerShell session if using Supabase CLI Management API commands.
4. **Vercel CLI or Dashboard Access** (only needed later in Phase J when you approve production cutover).
