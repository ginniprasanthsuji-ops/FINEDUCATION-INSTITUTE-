# FINEDUCATION CRM — Review checkpoint (2026-12-17)

**Branch:** `main`  
**Status:** Read-only source review completed. No database, Edge Function, Auth, Storage, secret, or production setting was changed.

## Files reviewed
- `docs/sql-drafts/customer_requests_admin_crm_review_only.sql`
- `docs/code-drafts/customer-requests-edge-function.ts`
- `docs/code-drafts/customer-portal-client.ts`
- `docs/CUSTOMER_ADMIN_CRM_API_CONTRACT.md`
- `docs/sql-drafts/customer_requests_admin_crm_rls_test_plan.md`

## Confirmed static contract alignment
- The customer Edge Function calls `public.create_customer_request` with the exact five SQL parameters: `p_idempotency_key`, `p_category`, `p_subject`, `p_details`, and `p_form_data`.
- SQL return columns match the Edge Function response mapping: `request_id`, `request_number`, `request_status`, `request_created_at`, and `idempotent_replay`.
- The ten canonical request categories and current SIP/ITR dynamic field keys are aligned across the adapter, Edge Function, and SQL allow-list.
- The SQL draft defines category-specific required fields, amount bounds, month/date validation, sensitive-value checks, durable per-user idempotency, and a database-side five-requests-per-ten-minute counter.
- The SQL draft creates the required-field trigger after defining its trigger function. The trigger is attached to INSERT and relevant UPDATE operations.
- The customer OTP/client draft invokes the `customer-requests` function and passes the UUID idempotency key in the `Idempotency-Key` header.

## Important implementation gaps
1. The browser client is a TypeScript module draft only. It is not imported by `index.html`, and the current static site has no verified bundling/build integration for this module.
2. The customer Edge Function is source-only and not deployed or runtime-tested.
3. The Admin CRM Edge Function/API is not implemented. The SQL draft has the admin status-transition RPC, but queue listing, request detail, admin notes, assignment, and admin UI still need implementation.
4. Customer request list/detail endpoints and a customer dashboard/status timeline UI are not implemented. The SQL draft only includes the customer-owned status-history RPC.
5. The SQL test plan remains unexecuted. Static text review does not prove PostgreSQL syntax, RLS behavior, transaction safety, or concurrent idempotency/rate-limit behavior.
6. OTP delivery depends on Supabase Auth phone/SMS configuration and provider setup; this has not been configured or tested.
7. KYC upload remains intentionally disabled.

## Safe next sequence
1. Add an isolated disposable Supabase project and synthetic test users.
2. Validate the SQL draft with PostgreSQL execution, effective grants/RLS inspection, and the complete RLS/concurrency test plan.
3. Runtime-test the customer Edge Function against that disposable project.
4. Implement and test the separate admin Edge Function with active `private.admin_users` membership checks on every request.
5. Add a proper frontend build/bundle path before importing the TypeScript client into the website.
6. Only after the production project identity and both database + Storage-object backups are explicitly confirmed, plan a separately approved production release.

## Production safety gates still unresolved
- The Supabase project `jlxyprsbyoxxrzeemlag` has not been explicitly confirmed as the intended FINEDUCATION production backend.
- A fresh database backup and a separate Storage-object backup/export have not been confirmed.
- Therefore no SQL execution, Edge Function deployment, Auth configuration, Storage policy change, or production frontend activation is authorized by this checkpoint.

## Verification boundary
This is a source-level review checkpoint only. No PostgreSQL parser/runtime, Supabase disposable project, browser build, OTP SMS, Edge Function invocation, or end-to-end test was executed.
