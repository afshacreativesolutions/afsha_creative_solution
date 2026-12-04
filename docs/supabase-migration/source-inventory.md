# Phase 2 / Phase B: Source Supabase Project Inventory (`gpwpeddtczkxhihapjwi`)

**Source Project Reference:** `gpwpeddtczkxhihapjwi` (`afsha-marketplace`)  
**Region:** Singapore (`ap-southeast-1`, Free Plan)  
**Project Status:** `ACTIVE_HEALTHY` (created `2026-11-24T06:24:52.047077Z`)  
**PostgreSQL Engine:** `PostgreSQL 17.12 on aarch64-unknown-linux-gnu` (`17.12.0.000` in Management API)  
**Inspection Date:** 2026-11-29  
**Inspection Mode:** Strictly read-only (`psql` `17.12` with `default_transaction_read_only=on`, Supabase REST/Auth/Storage APIs, `GET`-only Management API)

---

## 1. Database Schemas, Extensions & Live Drift Check

- **Non-System Schemas (8):** `auth` (`supabase_admin`), `extensions` (`postgres`), `graphql` (`supabase_admin`), `graphql_public` (`supabase_admin`), `public` (`pg_database_owner`), `realtime` (`supabase_admin`), `storage` (`supabase_admin`), `vault` (`supabase_admin`).
- **Installed Extensions (5):** `pg_stat_statements` `1.11` (`extensions`), `pgcrypto` `1.3` (`extensions`), `plpgsql` `1.0` (`pg_catalog`), `supabase_vault` `0.3.2` (`vault`), `uuid-ossp` `1.1` (`extensions`).
- **Views / Materialized Views / Sequences / Custom Enums in `public`:** `0` views, `0` materialized views, `0` sequences (all PKs use `uuid` `gen_random_uuid()`), `0` custom enums/domains (22 composite table row types).
- **Supabase Migration History (`supabase_migrations.schema_migrations`):** `NULL` (does not exist; migrations in `supabase/migrations/` were applied via SQL Editor).
- **Live Schema Drift vs. Repo Migrations:** **Zero application drift.** All 22 tables, 78 indexes, 5 `auth.users` FKs, 8 application functions, 15 `BEFORE UPDATE` triggers, 30 `public` RLS policies, and 14 `storage.objects` RLS policies match `supabase/migrations/*.sql`. The only extra object in `public` is Supabase's platform helper `public.rls_auto_enable()` paired with the `ensure_rls` event trigger.

---

## 2. Live Public Schema Tables, Row Counts & Relationships

| Table (`public.*`) | Live Rows | RLS | Foreign Key Relationships |
| --- | ---: | :---: | --- |
| `admin_users` | 1 | Enabled | `user_id` → `auth.users(id) ON DELETE CASCADE` |
| `categories` | 8 | Enabled | Referenced by `products` |
| `products` | 18 | Enabled | `category_id` → `categories(id) ON DELETE RESTRICT` |
| `product_images` | 162 | Enabled | `product_id` → `products(id) ON DELETE CASCADE` |
| `blog_posts` | 6 | Enabled | — |
| `customers` | 4 | Enabled | Referenced by `visitors`, `leads`, `marketing_subscriptions`, `message_logs` |
| `visitors` | 400 | Enabled | `customer_id` → `customers(id) ON DELETE SET NULL` |
| `visitor_sessions` | 503 | Enabled | `visitor_id` → `visitors(visitor_id) ON DELETE CASCADE` |
| `visitor_events` | 2,253 | Enabled | `visitor_id` → `visitors(visitor_id) ON DELETE CASCADE`, `session_id` → `visitor_sessions(session_id) ON DELETE SET NULL` |
| `leads` | 12 | Enabled | `customer_id` → `customers(id) ON DELETE CASCADE`, `visitor_id` → `visitors(visitor_id) ON DELETE SET NULL`, `session_id` → `visitor_sessions(session_id) ON DELETE SET NULL`, `product_id` → `products(id) ON DELETE SET NULL` |
| `consent_records` | 22 | Enabled | Logical `visitor_id` |
| `marketing_subscriptions` | 2 | Enabled | `customer_id` → `customers(id) ON DELETE CASCADE` |
| `marketing_campaigns` | 0 | Enabled | Referenced by `message_logs` |
| `message_logs` | 20 | Enabled | `campaign_id` → `marketing_campaigns(id) ON DELETE SET NULL`, `lead_id` → `leads(id) ON DELETE SET NULL`, `customer_id` → `customers(id) ON DELETE SET NULL` |
| `audit_logs` | 9 | Enabled | Logical `user_id` |
| `cms_pages` | 12 | Enabled | Referenced by `cms_page_drafts`, `cms_sections`, `cms_revisions` |
| `cms_page_drafts` | 12 | Enabled | `page_id` → `cms_pages(id) ON DELETE CASCADE`, `updated_by` → `auth.users(id) ON DELETE SET NULL` |
| `cms_sections` | 116 | Enabled | `page_id` → `cms_pages(id) ON DELETE CASCADE` |
| `cms_media` | 27 | Enabled | `uploaded_by` → `auth.users(id) ON DELETE SET NULL` |
| `cms_revisions` | 15 | Enabled | `page_id` → `cms_pages(id) ON DELETE CASCADE`, `created_by` → `auth.users(id) ON DELETE SET NULL` |
| `cms_site_settings` | 6 | Enabled | Referenced by `cms_site_setting_drafts` |
| `cms_site_setting_drafts` | 0 | Enabled | `setting_key` → `cms_site_settings(setting_key) ON DELETE CASCADE`, `updated_by` → `auth.users(id) ON DELETE SET NULL` |

### Five Foreign Keys Referencing `auth.users(id)`
1. `public.admin_users(user_id)` (`ON DELETE CASCADE`)
2. `public.cms_page_drafts(updated_by)` (`ON DELETE SET NULL`)
3. `public.cms_media(uploaded_by)` (`ON DELETE SET NULL`)
4. `public.cms_revisions(created_by)` (`ON DELETE SET NULL`)
5. `public.cms_site_setting_drafts(updated_by)` (`ON DELETE SET NULL`)

---

## 3. Indexes, Constraints, Functions, Triggers, Grants & RLS Policies

- **Indexes (`pg_indexes`):** **78** indexes across `public` (PKs, unique constraints, and query performance indexes).
- **Constraints (`information_schema.table_constraints`):** **265** total constraint rows (PKs, unique constraints, FKs, check constraints, and NOT NULL constraints).
- **Functions (`public`):** **9** total (`set_updated_at`, `handle_updated_at`, `is_catalog_admin`, `replace_product_images`, `save_cms_page_draft`, `publish_cms_page`, `unpublish_cms_page`, `is_cms_media_referenced`, plus Supabase platform helper `rls_auto_enable`).
  - Routine `EXECUTE` privileges verified: `is_catalog_admin` granted to `anon, authenticated`; admin RPCs (`replace_product_images`, `save_cms_page_draft`, `publish_cms_page`, `unpublish_cms_page`, `is_cms_media_referenced`) granted strictly to `authenticated`.
- **Triggers:** **15** `BEFORE UPDATE` triggers on `public` tables (`set_updated_at` / `handle_updated_at`), plus **13** Supabase-managed triggers in `storage`.
- **RLS Policies (`pg_policies`):** **44** total policies (**30** on `public` tables + **14** on `storage.objects`). Every `public` table has `rls_enabled = true`.
- **Table Grants (`information_schema.role_table_grants`):** **88** role-table grant entries across `anon`, `authenticated`, `service_role`, and `postgres` (including `anon` `INSERT` on `consent_records`, `anon` `SELECT` on published catalog/blog/CMS tables, and `service_role` full CRUD on CRM/CMS/catalog tables).

---

## 4. Authentication Inventory (`auth` Schema & Management API)

| Metric / Setting | Observed Value |
| --- | --- |
| GoTrue `auth.schema_migrations` | **85** migrations (latest: `20261116120000`) |
| Total `auth.users` | **1** (`dceab8d5-d6f8-4ed2-a3a1-840fdf562641`) |
| Confirmed Email / Phone / SSO / Anon | `1` / `0` / `0` / `0` |
| Password Hash Format (`left(encrypted_password, 4)`) | `$2a$` (bcrypt, 1 row) |
| `auth.identities` | **1** row (`provider: email`) |
| `auth.sessions` / `auth.refresh_tokens` / `auth.mfa_amr_claims` | `4` / `66` / `4` (do **not** migrate active sessions) |
| `auth.mfa_factors` / `auth.mfa_challenges` / `auth.one_time_tokens` | `0` / `0` / `0` |
| Auth Providers (Mgmt API) | `email` only (Google/GitHub/Apple/Facebook/Phone all `false`) |
| `site_url` / `uri_allow_list` | `http://localhost:3000` / `""` |
| `jwt_exp` / `refresh_token_rotation_enabled` | `3600`s / `true` (`reuse_interval: 10`) |
| Custom SMTP | None (`smtp_host: null`) |

---

## 5. Storage Inventory (`storage.buckets`, `storage.objects`, `pg_policies`)

| Bucket ID | Public? | Size Limit | Allowed MIME Types | Object Count | Total Bytes / MB |
| --- | --- | ---: | --- | ---: | ---: |
| `product-images` | **No** (`false`) | 8 MB (`8388608`) | `jpeg`, `png`, `webp`, `avif` | **163** | 21,518,236 B (~20.52 MB) |
| `blog-images` | **No** (`false`) | 8 MB (`8388608`) | `jpeg`, `png`, `webp`, `avif` | **0** | 0 B |
| `cms-media` | **Yes** (`true`) | 8 MB (`8388608`) | `jpeg`, `png`, `webp`, `avif` | **27** | 7,143,713 B (~6.81 MB) |
| `lead-attachments` | **No** (`false`) | 5 MB (`5242880`) | `jpeg`, `png`, `webp`, `avif` | **2** | 8,176,914 B (~7.80 MB) |
| **Total** | — | — | — | **192** | **36,838,863 B (~35.13 MB)** |

- Confirmed `storage.objects` has **14** RLS policies matching the 6 repo migrations (zero custom public override for `product-images/brand/afsha-logo.png`, confirming `product-images` is strictly private and the 163rd object `brand/afsha-logo.png` is an extra file in `product-images`).

---

## 6. Persisted Singapore URLs & Platform Services

- **Database URLs containing `gpwpeddtczkxhihapjwi.supabase.co`:**
  - `cms_media.public_url`: **27 / 27** rows
  - `cms_sections.content`: **20 / 116** rows
  - `cms_site_settings.setting_value`: **1 / 6** rows
  - `cms_revisions.revision_data`: **11 / 15** rows
- **Repository Hardcoded URLs:** 4 files in `email-templates/` (`brand-update.html`, `enquiry-received.html`, `new-product.html`, `special-offer.html`) pointing to `/object/public/product-images/brand/afsha-logo.png` (to be replaced with `https://www.afshacreative.in/email/afsha-logo.png` in Phase H).
- **Platform Services:**
  - Edge Functions: `[]` (none)
  - Project Secrets: `[]` (none)
  - Database Webhooks (`supabase_functions.hooks`): `NULL`
  - Scheduled Jobs (`cron.job`): `NULL`
  - Realtime (`supabase_realtime` publication tables): `0` tables attached
