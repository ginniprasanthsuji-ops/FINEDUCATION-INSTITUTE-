# Customer Requests + Admin CRM — RLS test plan

**Status:** Test cases specified but NOT executed. The companion SQL is a review-only draft and still requires disposable-project PostgreSQL syntax/runtime validation. No live database changes have been made.
**Companion SQL:** `docs/sql-drafts/customer_requests_admin_crm_review_only.sql`

## Test identities
Create three isolated test users in a non-production Supabase project:
- Customer A
- Customer B
- Admin A (provisioned in `private.admin_users` by a trusted operator, not through the client)

Also run anonymous/no-session checks.

## Required positive tests
1. Customer A can create a request through `public.create_customer_request(...)`; the function derives `customer_user_id` from `auth.uid()`.
2. Customer A can read their own request and its public request number/status.
3. Admin A can list requests from both customers.
4. Admin A can change status only through `public.admin_transition_customer_request`; direct table UPDATE is denied because both the UPDATE grant and UPDATE policy are absent. Assignment is disabled in this draft.
5. Admin A can read the private event log and admin notes, and add an admin note with their own user ID.
6. A request insert creates a `submitted` event; an allowed status change creates a `status_changed` event in the same transaction.
7. Customer A can call `get_my_customer_request_status_history` for their own request and receives only event type, new status, and timestamp.

## Required negative tests
1. Anonymous users cannot select, insert, update, or delete requests.
2. Customer A cannot read Customer B's request.
3. Customer A cannot insert a request on behalf of Customer B.
4. Customer A cannot set initial status to `resolved` or assign an admin.
5. Customer A cannot update or delete any request, including their own.
6. Customer A cannot read event logs, admin notes, or the admin membership table.
7. Customer A cannot create, activate, or modify an admin membership.
8. Admin A cannot directly UPDATE any request column using the authenticated client; status changes must use the audited RPC.
9. Admin A cannot change request owner, category, subject, details, or form data using the authenticated client.
10. An inactive admin cannot access admin-only rows.
11. A user with no active admin membership cannot invoke admin-only operations.
12. Invalid categories, empty/oversized subject/details, non-object form_data, and form_data over the size limit are rejected.
13. Direct table INSERT is denied; customers can create requests only through the validated RPC. Direct table access cannot bypass column grants or RLS.
14. Direct PostgREST insert with an unknown `form_data` key is rejected by the database trigger.
15. Category-specific form keys are accepted only for their matching category; e.g. ITR keys cannot be submitted for a SIP request.
16. Nested objects/arrays, oversized values, obvious PAN-like values, 12-digit Aadhaar-like values, and prohibited identity/bank fields are rejected. Regex checks are only heuristic; they do not detect every possible OTP or sensitive-data format.
16A. Direct calls to `public.create_customer_request(...)` reject missing mandatory SIP/ITR fields, empty required values, SIP amounts below ₹100 or above ₹1 crore, malformed month values, and invalid SIP dates through the new database trigger.
16B. Valid category-specific mandatory fields are accepted; optional blank form fields are omitted by the Edge Function adapter before it calls the RPC.
16C. Verify database-level required-field checks cannot be bypassed by calling the public RPC directly, without using the Edge Function.
17. Customer A cannot call status-history RPC for Customer B's request; response is not found and reveals no ownership information.
18. Customer-safe status history never includes actor IDs, admin notes, or private event details.

## Security review before production
- Inspect effective grants, RLS policies, function owners, SECURITY DEFINER search paths, and trigger behavior using the actual project roles.
- Verify `private` schema exposure is disabled in Supabase API settings; no private tables are exposed through PostgREST.
- Verify admin provisioning is performed only by a trusted operator/service role and never by a customer-editable profile field.
- Verify duplicate calls with the same customer + idempotency UUID return the original request and create only one audit event.
- Verify different customers may use the same UUID without sharing request data.
- Verify concurrent duplicate calls create exactly one request.
- Verify reusing an idempotency key with a different category/subject/details/form payload returns `idempotency_key_payload_mismatch` and does not create a second request.
- Verify the sixth new request inside a 10-minute window is rejected, the next window permits requests, and rejected attempts do not corrupt the counter.
- Add a complementary API/Edge Function or WAF rate limit; database limiting is not a substitute for network-level abuse controls.
- Add tests for every allowed and forbidden status transition through the RPC; verify no event is written for rejected transitions.
- Validate that the database form-data allow-list stays synchronized with the frontend and Edge Function schemas.
- Execute the new database-level required-field, amount-bound, and date/month trigger tests directly against PostgreSQL; the trigger is present in the draft but has not been runtime-tested.
- Confirm backups, retention, deletion rules, and audit access.
- KYC uploads are out of scope until private Storage policies, file validation, malware controls, <=1 MB verified compression, signed access, and retention are independently reviewed.

## Not covered / not yet implemented
This plan does not claim that customer request persistence, Admin CRM, notifications, customer status timeline, KYC upload, or live Supabase integration is implemented.

## Additional implementation gates

- The review-only SQL draft now specifies a durable per-customer idempotency key table, atomic create RPC, persistent per-customer 5-per-10-minute counter, and a database trigger for mandatory SIP/ITR fields and basic amount/date/month bounds. These are NOT runtime-tested; all listed concurrency and rollover tests remain blocked until disposable-project execution.
- Private schema must be absent from the Supabase Data API exposed-schema configuration; verify in Dashboard before test sign-off.
- Test with actual disposable Postgres/Supabase execution before any production migration. Static text checks do not establish SQL correctness.


## Admin SQL bridge RPC tests — added 2026-12-17

These tests are required for the new review-only functions:
- `public.admin_list_customer_requests`
- `public.admin_get_customer_request_detail`
- `public.admin_add_customer_request_note`

1. Anonymous caller invokes each Admin RPC: denied; no row or note data returned.
2. Authenticated non-admin invokes each Admin RPC: SQLSTATE `42501`.
3. Active admin lists the queue with no filters: only the documented queue columns are returned.
4. Active admin uses each valid status/category filter: only matching rows are returned.
5. Invalid status/category, malformed request-number prefix, limit 0/51, or half-specified cursor: SQLSTATE `22023`.
6. Active admin paginates with duplicate `created_at` values: tuple cursor `(created_at,id)` produces no duplicates or omissions.
7. Deactivate an admin after a valid session has been established, then invokes every Admin RPC: denied immediately.
8. Active admin fetches a known request detail: request, admin event history, and internal notes are returned.
9. Nonexistent request detail: not-found; no unrelated request data.
10. Active admin adds a valid note: returned note ID exists and note author equals `auth.uid()`.
11. Caller includes forged `admin_user_id` or actor fields in an API body: Edge Function rejects unknown keys; database RPC signature accepts no actor ID.
12. Customer invokes customer status-history RPC for own request: no internal notes or actor IDs.
13. Customer invokes customer status-history RPC for another user's request: not-found.
14. `PUBLIC` and `anon` have no EXECUTE on Admin bridge RPCs; `authenticated` has EXECUTE, with active membership still checked inside each function.
15. `private` remains absent from Data API exposed schemas; all private tables retain no direct grants to `anon` or `authenticated`.
16. Admin RPCs are invoked through a caller-scoped JWT client; tests must confirm `auth.uid()` is the signed-in admin, not service-role/null.
17. Admin queue projection does not return customer contact, details, form data, event rows, or internal notes.
18. Admin detail/notes responses are never reachable through the customer function or customer JWT.

**Execution status:** Not executed. These are test cases only. The SQL draft and RPCs remain review-only; validate on a disposable Supabase project before any production change.


## Customer Edge Function GET route tests — source added 2026-12-17

1. Customer A calls GET list: only rows with `customer_user_id = auth.uid()` are returned.
2. Active admin JWT accidentally calls customer GET list: only that admin user's own customer requests are returned, not the broader admin RLS queue.
3. Customer A reads own request detail: only the documented customer-safe columns are returned.
4. Customer A reads Customer B's request UUID: same 404 response as a nonexistent request.
5. Customer A reads a request after an admin note is added: no internal notes, admin IDs, or private event actor IDs appear.
6. Status history contains only `event_type, new_status, created_at`; it never returns event actor IDs or internal notes.
7. Invalid request UUID, malformed cursor, oversized cursor, invalid limit, and oversized query string are rejected.
8. Duplicate `created_at` timestamps paginate using the composite `(created_at,id)` order with no duplicate/omitted rows.
9. Customer list response excludes `customer_user_id, assigned_admin_id, details, form_data`.
10. Customer detail response excludes `assigned_admin_id, customer_user_id`, and all private fields.
11. GET does not parse a request body or require the POST idempotency header.
12. POST still requires UUID idempotency header and preserves existing create-request behavior.

**Execution status:** Not executed. These are test cases only; validate using at least two customer accounts and one active admin account on a disposable project.
