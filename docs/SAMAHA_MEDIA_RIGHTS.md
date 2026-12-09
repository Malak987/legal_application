# Samaha portraits — company-supplied authorization and remaining limitations

Original declaration date: 2026-11-02. Runtime cutover prepared: Phase 9B (2026-12-07 migration `20261207120000_samaha_directory.sql`; **not applied to Production**).

The owner/requester was explicitly asked how to handle the **26 original photographs**
with reviewed name/role/image-card associations but no independently documented
external reuse licence. The selected answer was **“لدي إذن باستخدام الصور” / “I have permission to use the photos.”**
No custom response, permission document, licensing URL, rights-holder identity,
or detailed licence terms were supplied.

## Two separate fields — never conflated

This is recorded as **company-supplied authorization**, not independent copyright
verification, a public-domain finding, an open licence, or proof that publication
grants rights:

* `publication_basis = 'company_supplied'` (with `display_policy = 'user_declared_permission'`
  and non-empty `permission_evidence` + `association_evidence`) authorizes displaying
  these 26 company-supplied portraits.
* `source_rights_status = 'unverified'` (also projected as `rights_status`) records,
  separately, that external source-site reuse rights remain unverified. It **does
  not block** company-authorized display and never implies an open licence.
  `source_rights_status = 'restricted'` always fails closed.
* A future open/documented licence uses `publication_basis = 'documented_license'`,
  `source_rights_status = 'permitted'`, and `display_policy = 'licensed'`
  (`SamahaMedia.isPermitted`). For the 26 current portraits `isPermitted` is false
  and `isSourceReference` is true.
* Display additionally requires exact EN subject binding (`alt_text.en == person.title.en`),
  reviewed `source_refs`, HTTPS `samaha-group.com` source URLs, matching
  `source_card_sha256`, and a content-addressed Storage object key.

**Hassan Ali (`team_live_e97bf38`) and Sherif El-Sebaie (`team_live_a1af742`) remain
without photographs** because their image/name associations conflict. Permission
does not resolve an identity conflict. Both SQL (`validate_dataset` and
`public_graph`) and Dart (`SamahaMedia` / `SamahaCatalog`) refuse any portrait for
these two IDs unless `association_status = 'company_confirmed'` with human
identity evidence; no association has been guessed. Their original source URLs
remain in the people records and review evidence. No random, generated, stock or
unrelated substitute photographs are used.

Before public release, the owner should retain the actual permission evidence,
confirm its scope, and resolve the two association conflicts. Phase 9B did **not**
deploy a migration, create/upload Production Storage objects, or change Production
services.

## Content authority and Storage delivery (Phase 9B)

* **Runtime source of truth:** Supabase only. `SamahaRepository` reads exclusively
  through `public.rpc_samaha_directory_manifest`, `rpc_samaha_directory_snapshot`,
  and `rpc_samaha_directory_entry` using the public anon key (no `Authorization`
  header, no direct table grants, `directory` schema locked behind `SECURITY DEFINER`
  functions with pinned `search_path`).
* **No runtime asset fallback:** `legal_app/lib/` never reads `assets/data/samaha/*.json`
  or `assets/images/samaha/*`. There is no `/samaha/offline` route and no directory
  button on `SupabaseConfigErrorScreen`. Unpublished, not-found, invalid-config,
  invalid-data and transport failures are distinct states; a valid published release
  with zero rows renders an honest empty state.
* **Historical import source:** `assets/data/samaha/` (9 documents) and
  `assets/images/samaha/` (26 files) remain the **reviewed import source** and test-only
  fixture input. Their bytes are unchanged. `import_raw_rows` stores all 109 canonical
  source rows (108 entities + `manifest.json`) for audit. Note that raw
  `manifest.update_policy` ("Versioned app assets…") is retained verbatim in the audit
  ledger only; runtime updates are governed by `directory.datasets` releases.
  Review manifests, archived HTML, old source ledgers and generation scripts remain
  **historical evidence**, never a second runtime dataset.
* **Deterministic release digest:** `supabase/tooling/samaha_directory_import.py`
  defines the canonical UTF-8 sorted-key JSON projection; for
  `samaha-local-2026-11-02-visual` (release_version 1) it produces
  `content_sha256 = 5b8c148ac0abf0d0f4e6bf78954b558057318f5be4cda5dc89b5031924be3263`.
  Upstream `source_archive_sha256` (`bdaeb94c…`) and `source_projection_sha256`
  (`e12afaeb…`) are preserved separately and not conflated with `content_sha256`.
* **Storage mapping:** public read-only bucket `samaha-directory-media`
  (2 MiB cap; `image/png`, `image/jpeg`, `image/webp`; browser roles have no write
  policy; `legal-documents` stays private PDF-only). Objects are uploaded by an
  approved service-role run with `upsert=false` and immutable cache headers to:
  `published/<dataset_id>/<media_id>_<sha256[:16]>.<ext>`.
  Public RPCs return `storage_bucket`, `storage_path`, `mime_type`, `byte_size`,
  `width`, `height`, `original_sha256` — never `legacy_asset_path` or `source_element`.
  Mobile resolves URLs strictly against the validated configured Supabase URL:
  `<supabaseUrl>/storage/v1/object/public/samaha-directory-media/<storage_path>`.
  Any HTTP URL, bucket/dataset/ID/SHA-16 mismatch, or image load error renders the
  neutral `SamahaImage` icon fallback.
* Editorial profiles remain informational company records: they are **not** platform
  lawyer accounts, Auth users, bookings, credentials, reviews or payment entities.
