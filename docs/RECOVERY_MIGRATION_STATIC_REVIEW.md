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
