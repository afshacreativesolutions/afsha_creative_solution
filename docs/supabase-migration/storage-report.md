# Phase 9 / Phase F: Storage Migration Report (`fdrnwbfngmtivfsrdrca`)

**Source Project:** `gpwpeddtczkxhihapjwi` (Singapore, `ap-southeast-1`, untouched)  
**Destination Project:** `fdrnwbfngmtivfsrdrca` (Mumbai, `ap-south-1`)  
**Backup Source:** `D:\SupabaseBackups\Afsha-Migration\storage\20261129-175724\`  
**Migration Script:** [`scripts/supabase-migration/migrate-storage.ps1`](file:///D:/devlopment/Projects/Afsha%20Creative%20Solution/afsha-creative-solution/scripts/supabase-migration/migrate-storage.ps1)  
**Status:** **COMPLETED & VERIFIED (`192 / 192` objects, `36,838,863` bytes, `14 / 14` RLS policies)**

---

## 1. Bucket Configuration Parity (`storage.buckets`)

| Bucket ID | Public? | Max File Size | Allowed MIME Types | Source vs. Mumbai |
| --- | :---: | ---: | --- | :---: |
| `product-images` | **No** (`false`) | 8 MB (`8388608`) | `image/jpeg`, `image/png`, `image/webp`, `image/avif` | **EXACT MATCH** |
| `blog-images` | **No** (`false`) | 8 MB (`8388608`) | `image/jpeg`, `image/png`, `image/webp`, `image/avif` | **EXACT MATCH** |
| `cms-media` | **Yes** (`true`) | 8 MB (`8388608`) | `image/jpeg`, `image/png`, `image/webp`, `image/avif` | **EXACT MATCH** |
| `lead-attachments` | **No** (`false`) | 5 MB (`5242880`) | `image/jpeg`, `image/png`, `image/webp`, `image/avif` | **EXACT MATCH** |

---

## 2. Object Counts, Byte Totals, MIME Types & SHA-256 Integrity

Every object was uploaded with `upsert: false`, original `contentType`, and original `cacheControl`, then re-downloaded from Mumbai and checked byte-for-byte + SHA-256 against the verified Phase C backup:

| Bucket ID | Source Objects | Mumbai Objects | Missing / Extra | Total Bytes | MIME Breakdown (Source = Mumbai) | SHA-256 Parity |
| --- | ---: | ---: | :---: | ---: | --- | :---: |
| `product-images` | 163 | **163** | 0 / 0 | 21,518,236 B | 160 `image/jpeg` (`17,092,874` B), 3 `image/png` (`4,425,362` B) | **163 / 163 PASS** |
| `blog-images` | 0 | **0** | 0 / 0 | 0 B | — | **N/A (Empty)** |
| `cms-media` | 27 | **27** | 0 / 0 | 7,143,713 B | 23 `image/jpeg` (`2,482,641` B), 4 `image/png` (`4,661,072` B) | **27 / 27 PASS** |
| `lead-attachments` | 2 | **2** | 0 / 0 | 8,176,914 B | 2 `image/png` (`8,176,914` B) | **2 / 2 PASS** |
| **Total** | **192** | **192** | **0 / 0** | **36,838,863 B** | — | **192 / 192 PASS** |

- Confirmed `product-images/brand/afsha-logo.png` (`94,139` bytes, `image/png`) uploaded and SHA-256 verified on Mumbai.

---

## 3. Storage RLS Policies (`storage.objects`)

Applied transactionally from `storage_policies.sql` (`BEGIN; SET LOCAL search_path = public, storage; ... COMMIT;`) and verified against Singapore (`pg_policies` where `schemaname = 'storage' AND tablename = 'objects'`):

- **Total Policies:** **14 / 14** exact match (`Admins delete/update/upload` for `blog-images`, `product-images`, `cms-media`; `Admins read/delete` for `lead-attachments`; `Public can read cms media objects`; `Public can sign published blog images`; `Public can sign published catalog images`).

---

## 4. Public & Private Access Control Verification (Mumbai `fdrnwbfngmtivfsrdrca`)

Read-only HTTP and Supabase JS Storage API checks executed against Mumbai:
1. **Public bucket (`cms-media`):** Anonymous `GET .../storage/v1/object/public/cms-media/seed/logo/logo-mark.png` → **`HTTP 200`**.
2. **Private bucket (`lead-attachments`):**
   - Public endpoint `GET .../storage/v1/object/public/lead-attachments/...` → **`HTTP 400`** (blocked).
   - `anon` client `.download(...)` → **Blocked** (`error` returned).
3. **Private bucket (`product-images`):**
   - Public endpoint `GET .../storage/v1/object/public/product-images/brand/afsha-logo.png` → **`HTTP 400`** (blocked, remains private).
   - `anon` `.createSignedUrl(...)` on a published product's image → **Signed URL generated and fetched `HTTP 200`**.

---

## 5. Next Required Step (Pending Explicit Approval)

- **Phase G (Service Configuration) & Phase H (Application Compatibility & CMS URL Rewrite):**
  - Reconfigure Mumbai Auth settings (`site_url`, `uri_allow_list` for `https://www.afshacreative.in`), rewrite persisted `gpwpeddtczkxhihapjwi.supabase.co` URLs inside Mumbai's `cms_media`, `cms_sections`, `cms_site_settings`, and `cms_revisions` to `fdrnwbfngmtivfsrdrca.supabase.co`, and update the 4 `email-templates/*.html` files to `https://www.afshacreative.in/email/afsha-logo.png`.
