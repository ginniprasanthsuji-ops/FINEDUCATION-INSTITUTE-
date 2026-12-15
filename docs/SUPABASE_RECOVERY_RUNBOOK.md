# FINEDUCATION Supabase Recovery Runbook

**Status:** Prepared from read-only inspection on 2026-12-15. This is a recovery plan, not an executed migration.

## Verified target

- The connected Supabase account currently lists one project: `finedu.inst@gmail.com's Project`.
- Project ref: `jlxyprsbyoxxrzeemlag`.
- Region: `ap-south-1`.
- Database: PostgreSQL 17; project status `ACTIVE_HEALTHY`.
- GitHub repository default branch: `main`.

The account listing reduces project ambiguity, but production ownership and intended deployment mapping should still be checked against the website's configured public Supabase URL before any database write.

## Confirmed database state

- `auth.users`: 0 rows.
- `public` base tables: 0.
- `public` views: 0.
- `public` routines: 2.
- Migration history: 19 entries.
- Edge Functions: four active (`sync-amfi-nav`, `delete-account`, `backfill-amfi-nav`, `save-profile-identity`).
- Storage buckets: private `avatars`; public `featured-posters`.

The current empty Auth and public-table state means no existing customer profile rows were found in this project at inspection time. It does not prove that storage objects, Auth settings, function secrets, DNS, or website deployment have no production dependencies.

## Migration history available for forward recovery

The project retains the SQL migration history before the final removal migration. The earlier sequence is:

1. `phase_1_profiles_auth_storage`
2. `phase_1_secure_pan_storage`
3. `phase_1_restrict_existing_rls_event_trigger`
4. `phase_1_secure_admin_role_check`
5. `phase_1_admin_role_check_invoker_hardening`
6. `phase_2_amfi_fund_data_schema`
7. `phase_2_scheme_return_calculation`
8. `phase_2_correct_one_year_return_formula`
9. `phase_3_fund_watchlist`
10. `phase_4_portfolio_holdings`
11. `phase_5_nfo_ipo_information`
12. `phase_6_featured_funds`
13. `phase_7_admin_scheme_meta_csv_policy`
14. `phase_3_4_rls_initplan_performance_optimization`
15. `consolidate_public_admin_read_policies`
16. `harden_public_table_grants`
17. `auto_create_profile_on_auth_signup`
18. `lock_down_signup_trigger_function`
19. `remove_7_phase_fineducation_features_restore_legacy_app`

The final migration explicitly dropped the profile, identity, schemes, NAV, returns, metadata, watchlist, portfolio, NFO, IPO and featured-fund tables, the profile trigger, admin-check functions, and the private schema. Do not replay the final migration.

## Active function compatibility issues

- `save-profile-identity` currently references `public.profile_identity` and `public.profiles`, which are absent. It is not compatible with the current schema.
- `sync-amfi-nav` depends on the missing schemes and NAV tables.
- `delete-account` depends on Auth and the avatars bucket; its complete runtime behaviour has not been tested.
- `backfill-amfi-nav` has not yet been inspected in this audit.

Do not advertise any of these workflows as operational until dependencies, secrets, auth, and end-to-end behaviour are tested.

## Safe forward-recovery sequence

### A. Reconfirm target and preserve evidence
- Verify the public Supabase URL configured by the website matches project ref `jlxyprsbyoxxrzeemlag`.
- Export/retain a database backup and record current migration history, bucket metadata, policies, Auth settings, and Edge Function versions.
- Preserve the existing migration history; do not delete or rewrite migration records.

### B. Restore core identity and authorization
- Recreate `profiles` with a constrained role model.
- Recreate protected PAN identity storage only if the feature is still required; keep PAN encrypted server-side and never expose ciphertext or keys to clients.
- Recreate the profile signup trigger and least-privilege grants.
- Recreate Admin authorization with a hardened server-side check. Do not allow users to self-promote by updating their role.
- Keep all customer data tables under RLS and test anon/authenticated/service-role access separately.

### C. Restore approved financial education data
- Recreate schemes, NAV history, and derived returns using the retained, corrected migration definitions.
- Restore watchlist and portfolio only as user-owned records with strict RLS.
- Restore NFO/IPO publishing only if those features remain in the approved website scope.
- Keep all stock-related content educational; do not implement personalised stock calls, price targets, stop-loss or buy/sell recommendations.

### D. Reconcile functions
- Update and test `save-profile-identity` against the restored schema before re-enabling its UI.
- Test AMFI sync against restored tables using a verified AMFI data sample; ensure idempotent upserts and date validation.
- Inspect `backfill-amfi-nav` before use.
- Test account deletion with a dedicated disposable Auth account and confirm storage cleanup semantics.

### E. Customer PWA and Admin CRM
- Build a real customer authentication flow; the current website Login/Sign Up modal is a WhatsApp enquiry form, not authentication.
- Build a separate protected Admin route. Keep Admin absent from public customer navigation.
- Enforce roles server-side and through RLS; hiding an Admin button is not authorization.
- Do not put Supabase service-role secrets in browser code.

## Required verification before production

- Schema: expected tables, columns, indexes, foreign keys, constraints and triggers exist.
- Security: RLS enabled on every customer-owned table; explicit grants; cross-user access denied; user role escalation denied.
- Auth: OTP signup/login, session refresh, logout, signup trigger, recovery and account deletion.
- Functions: valid JWT, invalid JWT, missing secrets, malformed payload, duplicate requests and real AMFI sample.
- Frontend: mobile layout, browser console, network failures, accessibility basics and regression checks for retained website navigation.
- Deployment: verify GitHub Pages/custom domain only after checks pass.

## Explicitly not performed

- No SQL DDL or data writes.
- No migration applied.
- No Edge Function deployed or modified.
- No secrets or Auth settings changed.
- No website deployment claimed.

## Next implementation gate

Prepare a reviewed, forward-only migration set in the repository, compare it against the retained migration SQL and current live catalog, then run it only after the production URL mapping and backup are confirmed. The migration should be additive/reconstructive and must not drop existing storage buckets or customer-facing website features.


## Frontend-to-project mapping check — 2026-12-15

A source scan of the current `main` branch website files found:

- `index.html` contains no Supabase URL, project ref, Supabase client initialization, or Supabase Auth calls.
- `corporate-desk.html` likewise contains no Supabase URL, project ref, client initialization, or Auth calls.
- The public `Login / Sign Up` modal is a WhatsApp enquiry form. Its JavaScript constructs an enquiry and opens WhatsApp; it does not create or authenticate an Auth user.
- The only visible fetch calls in the inspected frontend load local `market-updates.json` and `market-research.json`; jsPDF is loaded from a CDN.
- The connected Supabase API URL is `https://jlxyprsbyoxxrzeemlag.supabase.co`, but this endpoint is not referenced in the checked-in website source.

### Consequence

The repository does not currently prove that project `jlxyprsbyoxxrzeemlag` is the production backend for the public website. The Supabase account currently lists only this one project, but the site may be fully static or may have configuration outside the checked-in HTML. Treat this project as the connected FINEDUCATION Supabase project, not as a conclusively verified live website backend.

**Do not run recovery migrations or change Auth/Edge Function settings until the intended production mapping and backup are verified.**

## Backfill function inspection

The active `backfill-amfi-nav` function:
- Requires a bearer token, validates it through Supabase Auth, and checks `is_current_user_admin`.
- Restricts each historical date batch to 1–30 days.
- Downloads historical data from AMFI and upserts schemes and NAV rows, then calls `refresh_scheme_returns`.
- Depends on the missing `is_current_user_admin`, `schemes`, `nav_history`, and `refresh_scheme_returns` database objects. It cannot complete successfully against the currently inspected schema.
- Uses a wildcard CORS origin. The endpoint still requires a valid authenticated Admin token, but the allowed origin should be narrowed to the approved FINEDUCATION domains when the function is next revised and deployed.

No Edge Function was invoked and no data import was run during this inspection.


## Recovery design review — original migrations and active functions

Read-only inspection of the retained migration history confirms that the prior schema definitions are recoverable from the database migration ledger; the destructive final migration is the only recorded migration that removes the feature tables and profile objects.

### Recoverable schema inventory from retained migration SQL

- `profiles`: `user_id` FK to `auth.users`, full name, mobile, photo path, masked PAN, consent metadata, role constrained to `user|admin`, timestamps. The original migration grants authenticated users select and limited-column update only; the role column is not in the update grant.
- `profile_identity`: encrypted PAN ciphertext and encryption version. Original migration intended service-role-only access. A later migration moved it from the private schema to `public`, retaining service-role-only table grants. Keep PAN out of browser-readable profile data.
- Mutual-fund data: `schemes`, `nav_history`, `scheme_returns`, `scheme_meta`; public read only, service-role writes. Historical return calculation is performed by `refresh_scheme_returns(text)`.
- Customer data: `fund_watchlist` and `portfolio_holdings`, with owner-scoped RLS policies based on `auth.uid()`.
- Market information: `nfo_updates`, `ipo_updates`, and `featured_funds`, with published-row public reads and Admin-only writes in the retained policy migrations.
- The `avatars` bucket is private, JPEG-only, 300 KB maximum, with owner-folder policies.

### Additional active-function risks found

1. `save-profile-identity` validates the session and PAN format, encrypts PAN with AES-GCM, then upserts both `profile_identity` and `profiles`. It currently cannot complete because both tables are absent.
2. Its profile upsert omits the `role` field. Because the table definition gives `role` a default of `user`, this upsert must be reviewed and changed to a non-role-mutating update/upsert strategy before restoring or enabling the function; otherwise an existing Admin profile could be at risk of role demotion depending on PostgREST upsert semantics.
3. `sync-amfi-nav` and `backfill-amfi-nav` both depend on the missing `is_current_user_admin()` RPC and missing NAV tables/function. Neither was invoked.
4. `delete-account` authenticates the caller, removes avatar objects under that user's folder, then deletes the Auth user. It does not require any of the dropped public profile tables, but its CORS origin is currently wildcard and should be restricted before browser integration.

### Backup and restore gate

The Supabase backup documentation states that automatic daily backups are available for Pro, Team and Enterprise plans; Free projects should maintain exports. Storage object bytes are not included in database backups. The connected toolset does not expose a backup-list/export operation for this project, so backup availability has **not** been verified here.

Before any DDL:
1. In Supabase Dashboard open **Database → Backups** and verify a usable backup timestamp, or export a logical backup with the Supabase CLI.
2. Separately verify the Storage object backup/export for the private `avatars` bucket; database backup alone does not preserve Storage object bytes.
3. Record the approved recovery point and confirm whether the project is intended to be production or a development-only project.
4. Only then prepare and review forward-only migrations; do not replay the destructive removal migration.

### Current execution state

- Project is `ACTIVE_HEALTHY`, PostgreSQL 17.
- All inspected application tables in `public` are absent; the platform's `auth`, `storage`, and system schemas remain.
- Auth user count is zero from the prior audit.
- Supabase project security/performance/health issue checks currently report no findings, but that does not mean the missing application schema or Edge Function dependencies are healthy.
- No database DDL/DML, backup restore, Auth configuration change, Edge Function invocation/deployment, or production frontend integration was performed during this review.

## Live PostgreSQL catalog verification — 2026-12-15

A further read-only catalog query checked policies, application routines, triggers, and Auth user count.

- No RLS policies exist in the inspected `public` or `private` schemas because their application tables are absent.
- The only policies returned in the inspected schemas are Storage object policies:
  - public SELECT for `featured-posters`;
  - authenticated users can SELECT/INSERT/UPDATE/DELETE only their own `avatars` folder objects.
- The only routines remaining in `public` are:
  - `refresh_scheme_returns(p_scheme_code text)`, SECURITY DEFINER with an empty search_path setting;
  - `rls_auto_enable()`, an event-trigger routine with `search_path=pg_catalog`.
- There is no `is_current_user_admin()` routine in either `public` or `private`.
- The inspected Auth/Storage trigger catalog contains only platform Storage triggers; no application profile signup trigger was found.
- `auth.users` remains at 0 rows.

### Recovery implications

1. The AMFI sync and backfill functions cannot pass their Admin RPC check because `is_current_user_admin()` is absent.
2. The retained `refresh_scheme_returns` routine is present even though its dependent application tables are absent. Do not invoke it until its exact function definition and dependencies have been reviewed and the schema is restored.
3. The current Storage policies are still present and should be preserved; do not reset or replace the Storage schema or buckets during application-schema recovery.
4. Recreate the Auth profile trigger only after the profile table, grants, and role-protection rules have been validated.
5. Before recovery, inspect the exact definition and execute grants of the remaining SECURITY DEFINER routine. An empty search_path is a useful hardening measure only when all object references are schema-qualified; verify its body rather than assuming it is safe.

This catalog query was read-only. No policies, triggers, routines, tables, grants, or data were changed.

### Event-trigger and routine execution detail

A direct `pg_event_trigger` catalog read confirms the `ensure_rls` event trigger is enabled for `ddl_command_end` and calls `public.rls_auto_enable()`. It automatically enables RLS on newly created tables in `public`; retain and account for this behaviour in migration tests. Other listed event triggers are Supabase platform-managed.

The exact retained definition of `public.refresh_scheme_returns(text)` was inspected. It reads `public.schemes` and `public.nav_history`, then upserts `public.scheme_returns`; those dependencies are currently absent. Its EXECUTE privileges are limited to `postgres`, `service_role`, and `supabase_admin` in the inspected role catalog; `authenticated` and `anon` are not listed. Do not call it until its dependent tables and expected calculations have been restored and validated.

No function, event trigger, policy, or grant was changed.

## Additional Edge Function and migration-source audit — 2026-12-15

The current Supabase project and migration ledger were re-read. The ledger exposes 19 version/name records, but the connected `list_migrations` operation does not return the original SQL bodies. Therefore, do not claim that the complete historical SQL source has been recovered from this listing alone. Before producing a reconstruction migration, obtain the original migration files from the former authoring workspace/repository or another trusted source, and compare each definition with the live catalog.

### Edge Function review

Read-only source inspection of all four active functions confirms:

- `save-profile-identity` (version 3): validates the JWT, name, mobile, PAN format and consent; encrypts PAN with AES-GCM; writes `profile_identity` and `profiles` using service-role access. Its profile upsert omits `role`, which must be redesigned so it cannot overwrite an Admin role. It currently uses wildcard CORS.
- `sync-amfi-nav` (version 3): validates the user JWT and calls the missing `is_current_user_admin` RPC, then imports AMFI NAVAll data into missing `schemes` and `nav_history` tables and calls `refresh_scheme_returns`. It currently uses wildcard CORS.
- `backfill-amfi-nav` (version 1): validates the JWT and missing Admin RPC, restricts the requested historical range to 1–30 days, imports AMFI history, and calls the missing NAV tables/function. It currently uses wildcard CORS.
- `delete-account` (version 1): validates the JWT and explicit DELETE confirmation, removes avatar objects under the caller's folder, and deletes the Auth user. It currently uses wildcard CORS. Its avatar cleanup lists at most 1,000 objects and does not paginate; verify this before relying on it for accounts with larger avatar folders.

### Security and correctness work required before any function is exposed to the website

1. Restrict CORS to the approved FINEDUCATION production and development origins; do not guess additional domains.
2. Change profile persistence so user-editable profile fields are updated without writing or resetting `role`. Admin role assignment must be a separate, audited privileged process.
3. Keep PAN ciphertext and encryption keys server-side; never return PAN or ciphertext to the browser or log it.
4. Restore and test the Admin authorization RPC with a least-privilege design. Do not rely on user-editable Auth metadata for role authorization.
5. Validate AMFI source parser output, duplicate/idempotent upserts, date ranges, and return calculations using a known test sample before enabling either sync function.
6. Add pagination and a safe failure/retry strategy to avatar deletion, and test with a disposable Auth user and test objects.
7. Keep `verify_jwt=true` for these user-facing functions unless a documented alternative authentication design is reviewed.

### Backup documentation and account plan

Current Supabase documentation says automatic daily database backups are provided on Pro, Team, and Enterprise plans; Free projects should export backups regularly. Database backups do not include Storage object bytes. The current project tools do not expose a backup listing/export operation, and the organization plan/backup availability has not been verified. The private `avatars` bucket therefore needs a separate object export/backup.

### Current status

- No Edge Function was invoked, changed, or redeployed.
- No secrets or API keys were copied into the repository or this runbook.
- No SQL migration or data write was executed.
- No backup or restore was initiated.
- No website deployment or production backend mapping is claimed.


## Follow-up verification — 2026-12-15

### Frontend-to-project mapping remains unresolved

A further GitHub source search confirmed:
- The checked-in public frontend does not reference the connected project's API URL `https://jlxyprsbyoxxrzeemlag.supabase.co`, a Supabase client initialization, or Supabase Auth calls.
- The only Supabase URL found in the inspected `index.html` is an image URL under project ref `xqvnmkjynbkcujcrtubi`, pointing to a public `article-images` Storage object. This is evidence of an image asset dependency only; it does not establish that this project is the website's application backend.
- The checked-in `corporate-desk.html` and the public WhatsApp enquiry form are not verified as connected to the target project's Auth or database.

### Recovery migration storage safety adjustment

The forward recovery migration at `supabase/migrations/20261215000000_restore_fineducation_schema.sql` was revised on `main` so both bucket inserts use `ON CONFLICT (id) DO NOTHING`. This preserves existing bucket metadata instead of overwriting it. The revised file was fetched back and checked; no executable DROP TABLE, DROP SCHEMA, DELETE, or TRUNCATE statements were found.

### Current storage observation

A read-only query returned the two existing buckets and their metadata. The `storage.objects` table returned no grouped object rows at inspection time. This is not a substitute for a separately retained Storage export/backup.

### Execution gate

No database backup or Storage backup was verified through the available connected tools. Do not apply the recovery migration until the owner confirms the correct production project mapping and verifies a restorable database backup and any required Storage backup in Supabase Dashboard. The frontend/backend project mapping must be deliberately configured and documented before implementing Auth or profile workflows.


## Edge Function source review — 2026-12-15

Read-only source review of the four deployed functions was completed. No function was modified or redeployed.

### Confirmed findings
- All four functions are deployed with JWT verification enabled.
- All four source files currently set `Access-Control-Allow-Origin: *`. Restrict this to explicitly approved production/development origins before exposing browser calls; do not guess origins.
- `save-profile-identity` validates the caller JWT, name, mobile, PAN format, consent and a 32-byte base64 PAN encryption key. It encrypts PAN using AES-GCM and writes to `profile_identity` and `profiles`, which are currently absent.
- The profile upsert sends user-editable fields but does not send `role`. Before restoring the table, confirm a database default and trigger prevent role escalation; profile edits must never permit a caller to set or reset a privileged role.
- `sync-amfi-nav` and `backfill-amfi-nav` require the missing `is_current_user_admin` RPC and the missing schemes/NAV tables. They are not currently operational end-to-end.
- `delete-account` requires explicit `DELETE` confirmation and removes avatar files before deleting the Auth user. It lists at most 1,000 objects in the user's avatar folder and does not paginate; update and test this before relying on it for users with larger folders.
- Storage policies currently permit public read only for `featured-posters`, and owner-scoped operations for `avatars`. These policies were inspected read-only and not changed.

### Next safe implementation tasks
1. Confirm the exact production and development web origins and the intended Supabase project mapping.
2. Finalize the forward-recovery schema and verify role defaults, signup trigger, RLS, grants and private PAN access before applying it.
3. Update all four functions' CORS policy to the approved origins; keep JWT verification enabled.
4. Harden profile upsert so role assignment is exclusively privileged and audited.
5. Add pagination to avatar deletion and test with a disposable account.
6. Validate AMFI parser output against a current source sample before enabling NAV imports.
7. Run security advisors and end-to-end tests after schema recovery.

No database migration, Auth mutation, Storage mutation, or Edge Function deployment was performed in this review.


## Forward-recovery migration static review — 2026-12-15

The checked-in recovery migration was reviewed again without execution. Static checks confirmed:
- `profiles.role` defaults to `user` and is constrained to `user/admin`.
- Authenticated users receive column-level UPDATE only for `full_name, mobile, photo_path, updated_at`; the `role` column is not in that grant.
- The signup trigger inserts only `user_id, full_name, consent_at, consent_version`; it does not accept a role from user metadata.
- `profile_identity` is revoked from `public, anon, authenticated` and granted to `service_role` only.
- The final `is_current_user_admin()` definition is SECURITY INVOKER, with execute granted to authenticated and service_role; its SELECT depends on the caller's own-profile RLS visibility.
- `refresh_scheme_returns(text)` is revoked from public/anon/authenticated and executable by service_role only.
- No migration SQL change was made during this review.

### Execution remains blocked
The live project's public/private table listing still returns no application tables. The Supabase security issue check completed and returned no warning-or-higher findings, but that does not prove application correctness or backup recoverability. The frontend still has no confirmed mapping to this project. Do not apply the recovery migration until the owner verifies the intended project and a restorable database backup plus required Storage backup in the Supabase Dashboard.
