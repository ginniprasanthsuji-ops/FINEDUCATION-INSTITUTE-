# Customer GET API Source Review Checkpoint

**Date:** 2026-12-17  
**Branch:** `main`  
**Status:** Static source review only — not deployed or runtime-tested.

## Source updated

`docs/code-drafts/customer-requests-edge-function.ts` now supports:
- POST: existing authenticated create flow with UUID idempotency key.
- GET list: own requests only, allow-listed columns, stable descending keyset pagination, limit + 1 look-ahead.
- GET detail: own request only, customer-safe projection, customer-safe status-history RPC.

## Authorization detail

Both GET queries explicitly filter `customer_user_id = userResult.user.id` in addition to RLS. This is essential because the review-only SQL SELECT policy allows active admins to read requests as well. The customer API must not accidentally turn into an Admin queue if an admin token is passed to it.

The detail query returns only:
`id, request_number, category, subject, details, form_data, status, created_at, updated_at`.

The list query returns only:
`id, request_number, category, subject, status, created_at, updated_at`.

Status history is fetched via `public.get_my_customer_request_status_history(uuid)`, which checks request ownership and omits actor IDs and private notes.

## Static checks performed

All passed against the current source:
1. GET and POST method dispatch.
2. Detail route has both request ID and verified customer owner filters.
3. List route has verified customer owner filter.
4. Detail projection excludes owner and assignment IDs.
5. Customer-safe status-history RPC is used.
6. Limit + 1 pagination and cursor validation are present.
7. POST idempotency path remains present.
8. No service-role key usage.
9. Exact-origin CORS allow-list remains present.

## Required runtime validation

Not yet performed:
- Deno/TypeScript compile and lint.
- Supabase SQL migration execution on disposable project.
- Customer A / Customer B isolation using real JWTs.
- Admin JWT against customer routes must see only its own customer-owned rows.
- Pagination tests with duplicate timestamps.
- Customer-safe status-history and no-private-note tests.
- Browser/Android OTP and request flows.

No SQL was executed, no Edge Function was deployed, and no Auth/Storage/settings were changed. Production project identity and database plus separate Storage backup confirmations remain outstanding.
