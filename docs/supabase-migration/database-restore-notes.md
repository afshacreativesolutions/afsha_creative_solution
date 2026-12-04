# Phase 7 / Phase D & E: Database Restore Notes (`fdrnwbfngmtivfsrdrca`)

**Source Project:** `gpwpeddtczkxhihapjwi` (Singapore, `ap-southeast-1`, untouched)  
**Destination Project:** `fdrnwbfngmtivfsrdrca` (Mumbai, `ap-south-1`)  
**Backup Timestamp:** `20261129-175724`  
**Status:** **Phase E & Phase D COMPLETED & VERIFIED (`0` genuine discrepancies)**

---

## 1. Compatibility Adjustments Documented (Original Artifacts Preserved)

The original Phase C backup archive (`public_full.dump`) and original TOC list (`public_full_filtered.list`) were **not modified** (all `210 / 210` Phase C SHA-256 digests remain verified).

During the initial Phase D attempt, `pg_restore --use-list=public_full_filtered.list` failed on `CREATE SCHEMA public;` (`ERROR: schema "public" already exists`) and rolled back cleanly via `--single-transaction`.

A dedicated restore list [`public_full_restore.list`](file:///D:/SupabaseBackups/Afsha-Migration/database/20261129-175724/public_full_restore.list) (`251` retained TOC entries) was generated from `public_full_filtered.list` excluding **only** the 6 Supabase-managed schema-bootstrap / `supabase_admin` default-ACL entries:
1. `34; 2615 2200 SCHEMA - public pg_database_owner` (`CREATE SCHEMA public;`)
2. `4241; 0 0 COMMENT - SCHEMA public pg_database_owner`
3. `4242; 0 0 ACL - SCHEMA public pg_database_owner`
4. `2461; 826 16491 DEFAULT ACL public DEFAULT PRIVILEGES FOR SEQUENCES supabase_admin`
5. `2463; 826 16493 DEFAULT ACL public DEFAULT PRIVILEGES FOR FUNCTIONS supabase_admin`
6. `2462; 826 16492 DEFAULT ACL public DEFAULT PRIVILEGES FOR TABLES supabase_admin`

*(Plus `public.rls_auto_enable()` already excluded in `public_full_filtered.list`.)*

---

## 2. Execution Summary

1. **Phase E (Auth User & Identity Migration) — PASSED:**
   - Executed via [`scripts/supabase-migration/restore-database.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/restore-database.ps1) on clean Mumbai destination.
   - Restored `1` `auth.users` row (`dceab8d5-d6f8-4ed2-a3a1-840fdf562641`, `$2a$` hash preserved, generated `confirmed_at` omitted) and `1` `auth.identities` row (`provider = 'email'`, generated `email` omitted).
   - Verified read-only on Mumbai prior to Phase D (`orphan_admins = 0`, `confirmed_at IS NOT NULL`, `auth.identities.email IS NOT NULL`).
2. **Phase D (Transactional `pg_restore`) — PASSED:**
   - Executed:
     ```powershell
     pg_restore --use-list="D:\SupabaseBackups\Afsha-Migration\database\20261129-175724\public_full_restore.list" --single-transaction --exit-on-error --no-owner -d <DEST_DB_URL> "D:\SupabaseBackups\Afsha-Migration\database\20261129-175724\public_full.dump"
     ```
   - Completed cleanly (`exit 0`) in a single atomic transaction.

---

## 3. Verification Results (Singapore vs. Mumbai)

Executed via [`scripts/supabase-migration/compare-databases.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/compare-databases.ps1) and read-only `psql` checks:

### Schema, Auth & Security Object Parity
| Object Category | Singapore (`gpwpeddtczkxhihapjwi`) | Mumbai (`fdrnwbfngmtivfsrdrca`) | Status |
| --- | ---: | ---: | --- |
| `public` Tables | 22 | 22 | **MATCH** |
| `public` Indexes | 78 | 78 | **MATCH** |
| `public` Constraints | 254 | 254 | **MATCH** |
| `public` Foreign Keys (`convalidated = t`) | 23 | 23 | **MATCH** (includes all 5 FKs to `auth.users(id)`) |
| `public` Application Functions | 8 | 8 | **MATCH** |
| `public` Routine `EXECUTE` Grants | 9 | 9 | **MATCH** |
| `public` Triggers (`BEFORE UPDATE`) | 15 | 15 | **MATCH** |
| `public` RLS-Enabled Tables | 22 | 22 | **MATCH** |
| `public` RLS Policies | 30 | 30 | **MATCH** |
| `public` Table Grants | 530 | 530 | **MATCH** |
| `auth.users` / `auth.identities` | 1 / 1 | 1 / 1 | **MATCH** (`orphan_admins = 0`) |

### All 22 Table Row Counts (100% Exact Match)
`admin_users`: **1**, `audit_logs`: **9**, `blog_posts`: **6**, `categories`: **8**, `cms_media`: **27**, `cms_page_drafts`: **12**, `cms_pages`: **12**, `cms_revisions`: **15**, `cms_sections`: **116**, `cms_site_setting_drafts`: **0**, `cms_site_settings`: **6**, `consent_records`: **22**, `customers`: **4**, `leads`: **12**, `marketing_campaigns`: **0**, `marketing_subscriptions`: **2**, `message_logs`: **20**, `product_images`: **162**, `products`: **18**, `visitor_events`: **2,253**, `visitor_sessions`: **503**, `visitors`: **400**.

### Expected Platform-Managed / Deferred Differences (Not Discrepancies)
1. **Storage (Deferred to Phase F):** `storage_buckets` (`4` vs `0`), `storage_objects` (`192` vs `0`), `storage_policies` (`14` vs `0`).
2. **Excluded Platform Internals:** `public.rls_auto_enable()` / `ensure_rls` event trigger and `DEFAULT ACL ... supabase_admin` (already natively configured on Mumbai).
3. **Excluded Ephemeral Sessions:** `auth.sessions` (`4` vs `0`), `auth.refresh_tokens` (`66` vs `0`), `auth.mfa_amr_claims` (`4` vs `0`).
4. **CMS URLs (Completed in Phase H):** Persisted `gpwpeddtczkxhihapjwi.supabase.co` Storage URLs inside Mumbai's `cms_media` (`27` rows), `cms_sections` (`20` rows), `cms_site_settings` (`1` row), and `cms_revisions` (`11` rows) were transactionally rewritten to `fdrnwbfngmtivfsrdrca.supabase.co` with `0` remaining old references.

### Phase C Backup Integrity Re-Verification
- `verify-backup.ps1 -Timestamp 20261129-175724`: **`210 / 210`** SHA-256 checksums passed (`exit 0`).
