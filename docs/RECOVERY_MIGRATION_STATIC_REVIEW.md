# FINEDUCATION INSTITUTE — Recovery Migration Static Review

Date: 2026-12-15
Branch: main
File reviewed: `supabase/migrations/20261215000000_restore_fineducation_schema.sql`

## Scope
Compared the reconstructed recovery migration with the Supabase migration ledger (19 entries, ending with the destructive 20261214092354 migration). The recovery file intentionally reconstructs the retained non-destructive schema through migration 20261214084700 and excludes the destructive final migration. This was a source review only; the SQL was not executed.

## Correction committed
The reconstructed migration originally copied a broad grant-hardening statement that revoked privileges from **all** tables in the `public` schema. That could unintentionally change permissions on unrelated application tables if they exist when this recovery migration is eventually applied.

The block is now scoped to the tables created/restored by this migration only:
- profiles, profile_identity
- schemes, nav_history, scheme_returns, scheme_meta
- fund_watchlist, portfolio_holdings
- nfo_updates, ipo_updates, featured_funds

Commit: `21fbfd83912cc4706ffd0790c6868df481a870cc`

## Remaining review points before any execution
1. The current recovery file reconstructs migrations through `20261214084700`; it deliberately does not replay the later destructive migration `20261214092354`. Confirm this is the intended target schema and compare every object against the actual retained migration source/history before applying.
2. `is_current_user_admin()` is SECURITY INVOKER and reads the caller's own `profiles` row under RLS. This design depends on authenticated users retaining SELECT access to their own profile row; test anon, ordinary user, and trusted Admin cases in a disposable project.
3. Profile creation is represented by a trigger function in `private` and later replaced by `public.handle_new_auth_user()`. Confirm the final trigger binding is exactly one trigger and the trigger owner/privileges are correct after migration.
4. `profile_identity` contains encrypted PAN ciphertext and is service-role-only by grants/RLS. Verify no broad default privileges, views, functions, or Storage paths expose it.
5. Storage policies and existing bucket configuration need a live inventory. The migration uses `ON CONFLICT DO NOTHING`, intentionally preserving existing bucket configuration; that means existing bucket limits/MIME settings may not match the intended values and must be verified separately.
6. `refresh_scheme_returns` calculation and AMFI parser need fixture-based tests; this static review does not establish financial calculation correctness.
7. The schema contains no verified trusted Admin bootstrap path. Do not promote a user by client-side profile update or expose a self-service role escalation. Admin bootstrap must be performed through a separately authenticated owner-controlled process.

## Status
- Static review and targeted grant-scope correction committed to Main.
- No Supabase SQL migration applied.
- No data changed.
- Production execution remains blocked on verified database restore capability, separate Storage backup, and confirmation that the production website is connected to this exact Supabase project.


## Live Supabase verification — 2026-12-15

Read-only inspection of project `jlxyprsbyoxxrzeemlag` (ACTIVE_HEALTHY, PostgreSQL 17.12) found:

- The public schema currently contains **zero tables**. The migration ledger still has 19 entries, including the destructive final migration `20261214092354`. This confirms schema/ledger drift: migration history says the earlier feature migrations ran, but the current public schema is empty.
- No non-internal triggers were returned for the inspected `auth`, `public`, or `storage` schemas. In particular, no live Auth signup-to-profile trigger was found.
- The only application routines currently visible in `public` are `refresh_scheme_returns(text)` and `rls_auto_enable()`; the reconstructed `handle_new_auth_user()` and `is_current_user_admin()` are not currently present.
- Current Storage buckets:
  - `avatars`: private; 300 KiB limit; JPEG only.
  - `featured-posters`: public; 5 MiB limit; JPEG, PNG, WebP.
- Current Storage policies:
  - `avatars`: authenticated users can SELECT/INSERT/UPDATE/DELETE only objects whose first folder component equals their own `auth.uid()`.
  - `featured-posters`: public SELECT policy.
- Storage object-table grants include INSERT/UPDATE/DELETE/SELECT for anon and authenticated roles. RLS policies still constrain row access; do not broaden these policies. The public bucket intentionally exposes featured poster objects.
- No Storage configuration or policies were changed during this inspection.

## Consequence

The live database does not currently have the restored application tables or Auth profile trigger. A customer signup flow that depends on `public.profiles` cannot be assumed to work against this project until recovery is safely completed and tested. The existing Storage buckets and policies are present and should be preserved unless a separately reviewed change is required.

This remains a read-only inspection. No migration, SQL DDL, Auth setting, Storage setting, or Edge Function was changed. Backup/restore and production frontend-to-project mapping are still unverified; do not apply the recovery migration yet.
