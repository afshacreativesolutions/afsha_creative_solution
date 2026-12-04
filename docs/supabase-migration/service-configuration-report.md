# Phase 10 / Phase G: Mumbai Service Configuration & Parity Report (`fdrnwbfngmtivfsrdrca`)

**Source Project:** `gpwpeddtczkxhihapjwi` (Singapore, `ap-southeast-1`, untouched)  
**Destination Project:** `fdrnwbfngmtivfsrdrca` (Mumbai, `ap-south-1`)  
**Inspection Date:** 2026-11-29  
**Status:** **COMPLETED & VERIFIED** (Owner updated Mumbai Auth `site_url` and `uri_allow_list` in Supabase Dashboard; verified via Management API `GET` in Phase H preflight)

---

## 1. Application Auth Callback & Redirect Inspection (Codebase)

Verified across `app/`, `lib/`, and `components/`:
- `app/admin/actions.ts`: `supabase.auth.signInWithPassword({ email, password })` and `supabase.auth.signOut()`
- `lib/admin-auth.ts` & `lib/supabase/proxy.ts`: `supabase.auth.getUser()`
- **Routes Confirmed Absent:** Zero `/auth/callback` routes, zero `signInWithOAuth`, zero `resetPasswordForEmail`, zero `verifyOtp`, zero `exchangeCodeForSession`, and zero public customer sign-up flows exist in the repository.
- **Verified Allowed Origins:**
  - Production origin: `https://www.afshacreative.in` (admin login at `/admin/login`, landing at `/admin`)
  - Local development: `http://localhost:3000`, `http://127.0.0.1:3000`

---

## 2. Auth Site URL & Redirect URL Configuration (Verified)

Initially blocked by read-only PAT (`HTTP 403: Missing required permission(s): auth_config_write, project_admin_write`), then updated by the project owner in Mumbai Supabase Dashboard and verified via `GET /v1/projects/fdrnwbfngmtivfsrdrca/config/auth`:
- **`site_url`:** `"https://www.afshacreative.in"`
- **`uri_allow_list`:** `"https://www.afshacreative.in/**,http://localhost:3000/**,http://127.0.0.1:3000/**"`
- **Singapore (`gpwpeddtczkxhihapjwi`):** Unchanged (`site_url = "http://localhost:3000"`, `uri_allow_list = ""`).

---

## 3. Source vs. Mumbai Service Configuration Parity

| Service / Setting | Singapore (`gpwpeddtczkxhihapjwi`) | Mumbai (`fdrnwbfngmtivfsrdrca`) | Parity Status |
| --- | --- | --- | --- |
| **PostgreSQL Engine** | `17.12.0.000` | `17.12.0.002` | **Compatible (17.12)** |
| **GoTrue (`auth.schema_migrations`)** | `85` (`20261116120000`) | `85` (`20261116120000`) | **Exact Match** |
| **Auth Config (non-secret)** | `site_url: http://localhost:3000`, `uri_allow_list: ""`, `external_email_enabled: true`, `jwt_exp: 3600`, `disable_signup: false`, `password_min_length: 6`, TOTP MFA enabled, no OAuth/SMTP/hooks | Identical (`0` diffs across all non-secret Auth settings) | **Exact Match** *(Pending production `site_url` / `uri_allow_list` update)* |
| **PostgREST Config (non-secret)** | `db_schema: "public,graphql_public"`, `max_rows: 1000`, `db_extra_search_path: "public, extensions"` | Identical (`0` diffs) | **Exact Match** |
| **Network Restrictions** | `0.0.0.0/0`, `::/0` | `0.0.0.0/0`, `::/0` | **Exact Match** |
| **Database Extensions** | `pgcrypto` `1.3`, `uuid-ossp` `1.1`, `pg_stat_statements` `1.11`, `supabase_vault` `0.3.2`, `plpgsql` `1.0` | Identical (`5 / 5`) | **Exact Match** |
| **Database Objects & Data** | 22 tables, 78 indexes, 254 constraints, 23 FKs, 8 app functions, 15 triggers, 30 public RLS policies | Identical (`0` discrepancies) | **Exact Match** |
| **Storage Buckets / Objects / Policies** | 4 buckets, 192 objects (`36,838,863` B), 14 `storage.objects` policies | Identical (`0` discrepancies) | **Exact Match** |
| **Realtime Publication** | `supabase_realtime` (`puballtables=f`, 0 tables) | Identical | **Exact Match** |
| **Edge Functions & Custom Secrets** | `0` functions / `["SUPABASE_DB_URL"]` | `0` functions / `["SUPABASE_DB_URL"]` | **Exact Match** |
| **DB Webhooks & Cron Jobs** | `supabase_functions.hooks: NULL`, `cron.job: NULL` | `NULL` / `NULL` | **Exact Match** |

### Expected Platform-Specific Differences (Not Discrepancies)
1. **Project-Specific JWT Secret & API Keys:** Mumbai has its own project-scoped `jwt_secret`, `anon` key, and `service_role` key (as expected by design; active Singapore sessions are intentionally not migrated).
2. **Excluded Platform Event Trigger:** `public.rls_auto_enable()` / `ensure_rls` on Singapore was excluded cleanly; all 22 tables enable RLS explicitly on Mumbai.
3. **Excluded Ephemeral Auth Sessions:** `auth.sessions`, `auth.refresh_tokens`, and `auth.mfa_amr_claims` remain empty on Mumbai (`0` vs `4 / 66 / 4`) until admin signs in.

---

## 4. Service Configuration Checklist

| Item | Classification | Status | Action / Notes |
| --- | --- | --- | --- |
| Database extensions, tables, indexes, constraints, FKs | **Migrated automatically** | Complete | Verified via `pg_restore` + `compare-databases.ps1` |
| Database functions (8), triggers (15), table/routine grants | **Migrated automatically** | Complete | Verified via `psql` |
| Public RLS policies (30) & Storage RLS policies (14) | **Migrated automatically** | Complete | Verified via `compare-databases.ps1` |
| Storage buckets (4) & binary objects (192) | **Migrated automatically** | Complete | Verified SHA-256 `192 / 192` |
| Auth user (`dceab8d5-d6f8-4ed2-a3a1-840fdf562641`) & identity | **Migrated automatically** | Complete | Verified UUID & `$2a$` hash |
| Realtime publication (`supabase_realtime`) | **Verified parity** | Complete | 0 tables attached (matches Source) |
| Edge Functions, custom secrets, DB webhooks, `pg_cron` | **Not applicable** | Complete | None exist on Singapore (`0` / `NULL`) |
| OAuth providers & custom SMTP | **Not applicable** | Complete | None enabled on Singapore (email uses Resend in Next.js) |
| Auth **Site URL** & **Redirect URLs (`uri_allow_list`)** | **Reconfigured manually** | **Complete (Verified)** | Verified on Mumbai: `site_url = https://www.afshacreative.in`, `uri_allow_list = https://www.afshacreative.in/**,http://localhost:3000/**,http://127.0.0.1:3000/**` |
| Auth `disable_signup` setting | **Requires owner approval** | Optional | Currently `false` (matching Singapore). Can remain `false` for parity or be toggled `true` in Dashboard if invites-only is preferred |
| Next.js Resend & Meta WhatsApp webhooks | **External to Supabase** | Pending Phase J | Points to `https://www.afshacreative.in/api/webhooks/{resend,whatsapp}` (unchanged domain; continues working via Vercel env vars in Phase J) |
