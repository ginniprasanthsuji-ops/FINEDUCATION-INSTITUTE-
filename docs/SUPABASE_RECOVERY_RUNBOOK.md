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
