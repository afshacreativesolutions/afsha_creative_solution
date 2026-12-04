# Phase 6 / Phase C: Source Backup, Preflight Reconciliation & Recovery Report

**Source Project:** `gpwpeddtczkxhihapjwi` (Singapore, `ap-southeast-1`, PostgreSQL `17.12`)  
**Destination Project:** *Untouched in Phase C* (`fdrnwbfngmtivfsrdrca` — zero writes performed)  
**Backup Timestamp:** `20261129-175724`  
**Backup Root:** `D:\SupabaseBackups\Afsha-Migration\` (outside Git repository)  
**Verification Status:** **PASSED** (`verify-backup.ps1` exit code `0`, `210 / 210` SHA-256 checksums verified)

---

## 1. Scripts Created & Verified

All Phase C automation scripts live in `scripts/supabase-migration/` and contain zero hardcoded credentials:

1. [`scripts/supabase-migration/check-environment.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/check-environment.ps1) — Verifies PostgreSQL `17.12` CLI tools, Supabase CLI `3.4.0`, `.gitignore` protection for `.env.migration.local`, project references, and read-only DB connectivity (`default_transaction_read_only=on`).
2. [`scripts/supabase-migration/backup-source.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/backup-source.ps1) — Supports `-DryRun`, performs read-only `pg_dump` `17.12` exports, filters `public.rls_auto_enable()` cleanly while keeping the raw dump, encrypts Auth exports in memory, downloads all Storage objects with retry + size verification, exports sanitized metadata, generates SHA-256 digests, and invokes verification.
3. [`scripts/supabase-migration/verify-backup.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/verify-backup.ps1) — Verifies file presence, non-zero sizes, BOM-free UTF-8 SQL encoding, absence of secret/hash strings in SQL files, `pg_restore --list` TOC integrity, in-memory Auth decryption + HMAC-SHA256 validation, Storage disk count/byte parity, and all `210` SHA-256 checksums.

---

## 2. Backup Inventory (`20261129-175724`)

### A. Application Database (`D:\SupabaseBackups\Afsha-Migration\database\20261129-175724\`)
| File | Size (Bytes) | Purpose |
| --- | ---: | --- |
| `public_full.dump` | 398,973 | Custom-format PostgreSQL `17.12` archive (`pg_dump --schema=public --no-owner -Fc`, 273 TOC entries) |
| `public_full_filtered.list` | 18,285 | Filtered `pg_restore` TOC list (`257` non-comment entries: `22` `TABLE DATA`, `8` `FUNCTION`, `15` `TRIGGER`, `30` `POLICY`, `35` `ACL`, plus tables/indexes/constraints; excludes `rls_auto_enable()`) |
| `public_schema_raw.sql` | 77,267 | Unmodified plain-SQL `pg_dump --schema=public --schema-only --no-owner` (`9` functions including `rls_auto_enable()`) |
| `public_schema.sql` | 78,133 | BOM-free UTF-8 plain-SQL schema with `public.rls_auto_enable()` removed (`8` functions; 30 removed lines logged in `reports\20261129-175724\schema-filter-notes.txt`) |
| `public_data.sql` | 1,425,300 | Plain-SQL `pg_dump --schema=public --data-only --no-owner` covering all 22 `public` tables |
| `storage_policies.sql` | 4,142 | BOM-free UTF-8 `DROP POLICY IF EXISTS` + `CREATE POLICY` statements for all 14 `storage.objects` RLS policies |

#### Live Row Count Snapshot (`metadata\20261129-175724\table_row_counts.json`)
`admin_users`: **1**, `audit_logs`: **9**, `blog_posts`: **6**, `categories`: **8**, `cms_media`: **27**, `cms_page_drafts`: **12**, `cms_pages`: **12**, `cms_revisions`: **15**, `cms_sections`: **116**, `cms_site_setting_drafts`: **0**, `cms_site_settings`: **6**, `consent_records`: **22**, `customers`: **4**, `leads`: **12**, `marketing_campaigns`: **0**, `marketing_subscriptions`: **2**, `message_logs`: **20**, `product_images`: **162**, `products`: **18**, `visitor_events`: **2,253**, `visitor_sessions`: **503**, `visitors`: **400**.

### B. Exact `public` Function Reconciliation (8 Application Functions vs. 9 Raw Functions)
Verified directly against `public_schema_raw.sql`, `public_schema.sql`, and `public_full_filtered.list`:

| # | Function Name & Signature | Type / Purpose | In `public_schema_raw.sql` | In `public_schema.sql` & `public_full_filtered.list` |
| --- | --- | --- | :---: | :---: |
| 1 | `public.handle_updated_at()` | Trigger function (`customers`, `visitors`, `leads`, `marketing_*`, `message_logs`) | Yes | **Yes** |
| 2 | `public.is_catalog_admin()` | Security-definer RLS helper (`admin_users`) | Yes | **Yes** |
| 3 | `public.is_cms_media_referenced(p_storage_path text)` | Security-definer CMS media delete guard RPC | Yes | **Yes** |
| 4 | `public.publish_cms_page(p_page_id uuid, p_note text)` | Security-definer CMS publish RPC | Yes | **Yes** |
| 5 | `public.replace_product_images(p_product_id uuid, p_images jsonb)` | Security-definer product gallery RPC | Yes | **Yes** |
| 6 | `public.save_cms_page_draft(p_page_id uuid, p_meta jsonb, p_sections jsonb)` | Security-definer CMS draft save RPC | Yes | **Yes** |
| 7 | `public.set_updated_at()` | Trigger function (`categories`, `products`, `blog_posts`, `cms_*`) | Yes | **Yes** |
| 8 | `public.unpublish_cms_page(p_page_id uuid)` | Security-definer CMS unpublish RPC | Yes | **Yes** |
| 9 | `public.rls_auto_enable()` | Optional Supabase platform `event_trigger` helper (`ensure_rls`) | Yes | **Excluded intentionally** |

*(Summary: Source has **9** functions in `public` total = **8** application functions + **1** Supabase platform helper `rls_auto_enable()`. Clean restore targets contain exactly the **8** application functions.)*

### C. Auth Backup & Independent In-Memory Decryption Test (`D:\SupabaseBackups\Afsha-Migration\auth\20261129-175724\`)
| File | Size (Bytes) | Security & Verification |
| --- | ---: | --- |
| `auth_export.enc` | 1,824 | **AES-256-CBC + Encrypt-then-MAC HMAC-SHA256** encrypted JSON (`1` user + `1` identity) |
| `auth_export.key.dpapi` | 294 | 64-byte AES+HMAC key protected with **Windows DPAPI (`DataProtectionScope::CurrentUser`)** |
| `auth_summary.json` | 389 | Non-secret summary (`plaintext_on_disk: false`, `gotrue_latest_migration: "20261116120000"`) |

#### Independent In-Memory Decryption Verification Results (Zero Plaintext Written or Logged)
- `hmac_valid`: **`true`**
- `users_count`: **`1`**, `identities_count`: **`1`**
- `user_uuid_matches`: **`true`** (`dceab8d5-d6f8-4ed2-a3a1-840fdf562641`)
- `user_email_confirmed`: **`true`**, `user_bcrypt_prefix_valid`: **`true`** (`$2a$`)
- `user_col_count`: **`34`** (`omits_generated_confirmed_at: true`)
- `identity_user_id_matches`: **`true`**, `identity_provider`: **`"email"`**, `identity_col_count`: **`8`** (`omits_generated_email: true`)

### D. Storage Backup (`D:\SupabaseBackups\Afsha-Migration\storage\20261129-175724\`)
| Bucket | Visibility | Objects Downloaded | Total Size (Bytes) | Size Verification |
| --- | --- | ---: | ---: | --- |
| `product-images` | Private (`false`) | **163** | 21,518,236 | Exact byte match (includes `brand/afsha-logo.png`) |
| `blog-images` | Private (`false`) | **0** | 0 | Verified empty |
| `cms-media` | Public (`true`) | **27** | 7,143,713 | Exact byte match |
| `lead-attachments` | Private (`false`) | **2** | 8,176,914 | Exact byte match |
| **Total** | — | **192** | **36,838,863** | **All 192 files verified on disk** |

### E. Checksums (`checksums\20261129-175724\sha256sums.txt`)
- `sha256sums.txt` (35,902 B) records **`210`** file digests (`6` database + `3` auth + `192` storage + `8` metadata + `1` report).
- Re-verified via `verify-backup.ps1 -Timestamp 20261129-175724`: **`210 / 210` passed** (`0` missing, `0` mismatched, `0` unreadable).

---

## 3. Validated Mumbai Restore Ordering & No-Duplication Guarantee

### Five `public` Foreign Keys Referencing `auth.users(id)` (Verified in `public_schema.sql`)
1. `public.admin_users(user_id)` → `auth.users(id) ON DELETE CASCADE`
2. `public.cms_media(uploaded_by)` → `auth.users(id) ON DELETE SET NULL`
3. `public.cms_page_drafts(updated_by)` → `auth.users(id) ON DELETE SET NULL`
4. `public.cms_revisions(created_by)` → `auth.users(id) ON DELETE SET NULL`
5. `public.cms_site_setting_drafts(updated_by)` → `auth.users(id) ON DELETE SET NULL`

### Required Execution Order (Prevents FK Failures & Duplicate Restores)
1. **Step 1 — Auth First (Phase E):** Decrypt `auth_export.enc` in memory using `auth_export.key.dpapi` and transactionally `INSERT` the single `auth.users` row (34 columns, omitting generated `confirmed_at`) and `auth.identities` row (8 columns, omitting generated `email`) into Mumbai `fdrnwbfngmtivfsrdrca`. Verify `auth.users` count = `1` (`dceab8d5-d6f8-4ed2-a3a1-840fdf562641`).
2. **Step 2 — Application Database Restore (Phase D, Single Non-Duplicate Method):**
   - **Primary Method (Recommended):** Restore `public` schema, data, constraints, indexes, 8 functions, 15 triggers, 30 RLS policies, and 35 ACLs in **one atomic command** from `public_full.dump` using `public_full_filtered.list`:
     ```powershell
     pg_restore --use-list="D:\SupabaseBackups\Afsha-Migration\database\20261129-175724\public_full_filtered.list" --single-transaction --exit-on-error --no-owner -d "$env:DEST_DB_URL" "D:\SupabaseBackups\Afsha-Migration\database\20261129-175724\public_full.dump"
     ```
   - **NEVER run `public_schema.sql` or `public_data.sql` after `pg_restore`**, because `public_full.dump` (`public_full_filtered.list`) already contains all 22 `TABLE DATA` entries and all DDL/RLS/ACLs. (`public_schema.sql` and `public_data.sql` exist strictly as an alternative plain-SQL fallback if `pg_restore` is not used.)
   - Post-restore URL rewrite (Phase D/H): Update `gpwpeddtczkxhihapjwi.supabase.co` → `fdrnwbfngmtivfsrdrca.supabase.co` inside `cms_media`, `cms_sections`, `cms_site_settings`, and `cms_revisions` (wrapped in a transaction with pre/post counts).
3. **Step 3 — Storage Buckets, Binaries & `storage.objects` RLS Policies (Phase F):**
   - Create the 4 buckets from `storage-buckets.json` (`product-images`, `blog-images`, `cms-media`, `lead-attachments`).
   - Upload all 192 files preserving paths and MIME types.
   - Apply `storage_policies.sql` **after** `public.is_catalog_admin()`, `public.product_images`, `public.products`, and `public.blog_posts` exist.

---

## 4. Singapore Point-in-Time Recovery (PITR) Procedure & Limitations

Because Singapore (`gpwpeddtczkxhihapjwi`) is **never modified** during migration, Singapore itself remains intact as the primary rollback target prior to any new production writes on Mumbai. If Singapore ever needed restoration from this backup (`20261129-175724`):

### Recovery Steps (If Restoring Into Singapore or a Fresh Project)
1. Run `scripts/supabase-migration/verify-backup.ps1 -Timestamp 20261129-175724` to verify SHA-256 integrity.
2. Restore Auth user/identity in-memory from `auth_export.enc` + `auth_export.key.dpapi` (using `ON CONFLICT (id) DO NOTHING` or onto a clean `auth` schema).
3. If restoring into a fresh empty project, run `pg_restore --use-list=public_full_filtered.list --single-transaction --exit-on-error --no-owner`. *(If restoring over an existing populated `public` schema, an explicit owner-approved clean/recreate plan is required first — never run `DROP`/`TRUNCATE` implicitly.)*
4. Recreate the 4 Storage buckets, upload all 192 binaries from `storage\20261129-175724\`, and apply `storage_policies.sql`.

### Explicit Limitations of This Snapshot
1. **Logical Point-in-Time Snapshot (`20261129-175724`), Not Continuous WAL PITR:** Any writes occurring on Singapore after `20261129-175724` (new leads, visitors, consent records, `lead-attachments`, CMS edits) are not in this archive unless captured by a fresh backup or cutover delta sync.
2. **Active Sessions Excluded:** `auth.sessions` (4), `auth.refresh_tokens` (66), and `auth.mfa_amr_claims` (4) are excluded by design; administrators must sign in again after recovery.
3. **DPAPI Workstation & User Binding:** `auth_export.key.dpapi` is encrypted with `DataProtectionScope::CurrentUser` on this specific Windows machine and user account; it cannot be decrypted on another host or Windows user profile.
4. **Excluded Platform Event Trigger:** `public.rls_auto_enable()` / `ensure_rls` is excluded (all 22 tables enable RLS explicitly in DDL).
5. **No Cross-Write Auto-Merge:** Once production traffic writes to Mumbai after cutover, rolling back to Singapore without reconciling new Mumbai leads/CMS edits would cause data divergence.

---

## 5. Final Preflight Verification Results

Re-ran `scripts/supabase-migration/verify-backup.ps1 -Timestamp 20261129-175724`:
- `All 16 required metadata/database/auth files exist and are non-empty.` — **PASS**
- `SQL backups readable, secret-free, BOM-free UTF-8, filtered cleanly, and pg_restore TOC verified (273 entries).` — **PASS**
- `Encrypted Auth payload verified (HMAC-SHA256 valid, 1 user, 1 identity, UUID & bcrypt hash preserved).` — **PASS**
- `Storage backup verified: 192 objects, 36838863 bytes across 4 buckets.` — **PASS**
- `SHA-256 verification passed for all 210 files.` — **PASS**
