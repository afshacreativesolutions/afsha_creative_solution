# Phase 3 / Phase B: Destination Mumbai Project Readiness (`fdrnwbfngmtivfsrdrca`)

**Destination Project Reference:** `fdrnwbfngmtivfsrdrca` (`afsha-marketplace-india`)  
**Target Region:** Mumbai, India (`ap-south-1`, Free Plan)  
**Project Status:** `ACTIVE_HEALTHY` (created `2026-11-29T08:56:25.470258Z`)  
**Inspection Date:** 2026-11-29  
**Inspection Mode:** Strictly read-only (`psql` `17.12` with `default_transaction_read_only=on`, `GET`-only Management API, Storage/Auth Admin APIs)

---

## 1. Local Workstation Tooling Readiness

| Tool | Status | Version / Location | Notes |
| --- | --- | --- | --- |
| `node` / `npm` / `npx` | **Ready** | Node `v24.17.0` | Already installed |
| `git` | **Ready** | `C:\Program Files\Git\cmd\git.exe` | `.gitignore` `.env*` ignores `.env.migration.local` |
| `pg_dump` | **Installed & Verified** | PostgreSQL `17.12` (`%LOCALAPPDATA%\Programs\postgresql\pgsql\bin`) | Exact major/minor match to Source & Destination PG `17.12` |
| `pg_restore` | **Installed & Verified** | PostgreSQL `17.12` (`%LOCALAPPDATA%\Programs\postgresql\pgsql\bin`) | Ready |
| `psql` | **Installed & Verified** | PostgreSQL `17.12` (`%LOCALAPPDATA%\Programs\postgresql\pgsql\bin`) | Verified read-only connectivity to both Source & Destination |
| `supabase` CLI | **Installed & Verified** | `3.4.0` (`%LOCALAPPDATA%\Programs\supabase`) | Ready |
| `docker` (Docker Desktop) | **Deferred** | Not installed | Not needed when using native `pg_dump`/`psql` `17.12` |

---

## 2. Source vs. Destination Verification Matrix

| Check | Source (`gpwpeddtczkxhihapjwi`, `ap-southeast-1`) | Destination (`fdrnwbfngmtivfsrdrca`, `ap-south-1`) | Compatibility |
| --- | --- | --- | --- |
| Status | `ACTIVE_HEALTHY` | `ACTIVE_HEALTHY` | **PASS** |
| PostgreSQL Version | `17.12` (`17.12.0.000`) | `17.12` (`17.12.0.002`) | **EXACT MATCH** |
| Non-System Schemas | 8 (`auth`, `extensions`, `graphql`, `graphql_public`, `public`, `realtime`, `storage`, `vault`) | 8 (identical) | **EXACT MATCH** |
| Installed Extensions | `pg_stat_statements` `1.11`, `pgcrypto` `1.3`, `plpgsql` `1.0`, `supabase_vault` `0.3.2`, `uuid-ossp` `1.1` | Identical (5/5) | **EXACT MATCH** |
| `public` Objects | 22 tables, 78 indexes, 9 functions, 15 triggers, 30 policies | **Empty** (0 tables, 0 views, 0 functions, 0 triggers, 0 policies) | **CLEAN & READY** |
| GoTrue `auth.schema_migrations` | `85` migrations (latest: `20261116120000`) | `85` migrations (latest: `20261116120000`) | **EXACT MATCH** |
| `auth.users` / `auth.identities` | 1 user (`dceab8d5-d6f8-4ed2-a3a1-840fdf562641`), `$2a$` bcrypt, 1 identity | `0` users, `0` identities, `0` sessions | **CLEAN & COMPATIBLE** |
| `storage.buckets` / `objects` | 4 buckets, 192 objects, 14 `storage.objects` policies | `0` buckets, `0` objects, `0` `storage.objects` policies | **CLEAN & READY** |
| `storage` Triggers | 13 Supabase-managed triggers | 13 identical Supabase-managed triggers | **EXACT MATCH** |
| Realtime Publication | `supabase_realtime` (`puballtables=f`, 0 tables) | `supabase_realtime` (`puballtables=f`, 0 tables) | **EXACT MATCH** |
| Edge Functions / Secrets | `0` functions / `0` secrets | `0` functions / `1` default `SUPABASE_DB_URL` | **CLEAN** |
| `supabase_migrations.schema_migrations` | `NULL` | `NULL` | **MATCH** |

---

## 3. Auth Migration Compatibility Details (`auth.users` & `auth.identities`)

- Both Source and Destination run the **exact same GoTrue schema** (`85` migrations, latest `20261116120000`).
- Source password hash prefix is `$2a$` (standard bcrypt), which is natively verified by GoTrue on Mumbai.
- Destination generated columns (`is_generated = 'ALWAYS'`) verified via `information_schema.columns`:
  - `auth.users.confirmed_at` (`ALWAYS`)
  - `auth.identities.email` (`ALWAYS`)
- **Confirmed Safe Auth Migration Approach (Phase E):**
  - Export and insert the single `auth.users` row (`dceab8d5-d6f8-4ed2-a3a1-840fdf562641`) and its corresponding `auth.identities` row using explicit column lists that **omit** `confirmed_at` and `email` (generated columns).
  - Preserve exact UUID and `$2a$` `encrypted_password` hash.
  - Do **not** migrate `auth.sessions`, `auth.refresh_tokens`, or `auth.mfa_amr_claims` (4 sessions / 66 tokens on Singapore); administrator re-authenticates cleanly on Mumbai after cutover.

---

## 4. Infrastructure Boundaries & Restore Strategy

1. **Preserve Destination Infrastructure:** Never drop or overwrite `auth`, `storage`, `extensions`, `realtime`, `vault`, `graphql`, or `graphql_public`.
2. **Exclude `public.rls_auto_enable` / `ensure_rls`:** Source has the optional `ensure_rls` event trigger calling `public.rls_auto_enable()`. All 22 application tables explicitly execute `ENABLE ROW LEVEL SECURITY`, so restoring application tables/functions/triggers/policies/grants cleanly without copying platform event triggers avoids permission errors.
3. **Continuous Production Writes Strategy:**
   - Singapore continues serving live production traffic (`leads`, `customers`, `visitors`, `visitor_sessions`, `visitor_events`, `consent_records`, `message_logs`, `audit_logs`, `lead-attachments`) during Phases C–I.
   - Before Phase J Vercel production cutover, execute a brief maintenance/write-freeze window (or delta sync by `created_at`/`updated_at` + any new `lead-attachments` objects) followed by final row-count/FK verification before switching Vercel environment variables.

---

## 5. Readiness Verdict

**Destination Mumbai (`fdrnwbfngmtivfsrdrca`) is 100% READY for Phase C (Backup) and subsequent Phases D–F.**  
All source and destination database, Auth, and Storage checks are complete and compatible.
