# Admin Customer Requests Edge Function — Source Review

**Date:** 2026-12-17  
**Branch:** `main`  
**Source:** `docs/code-drafts/admin-customer-requests-edge-function.ts`  
**Status:** Static source review only — not compiled, deployed, or runtime-tested.

## Implemented in the source draft

- Bearer token is verified with Supabase Auth `getUser(token)`.
- Supabase client forwards the caller's Authorization header; database RPCs retain caller identity.
- Exact-origin CORS allow-list is required when an Origin header is present.
- GET queue calls `admin_list_customer_requests`, validates filters and uses a base64url keyset cursor.
- SQL queue function returns one look-ahead row (`p_limit + 1`) so the Edge Function can determine `next_cursor`.
- GET detail calls `admin_get_customer_request_detail`.
- PATCH status calls `admin_transition_customer_request`.
- POST note calls `admin_add_customer_request_note`.
- Request IDs are UUID-validated; body size and query-string size are bounded.
- Mutation bodies reject unexpected keys and do not accept actor/admin IDs.
- No service-role key is read or used; no direct PostgREST access to `private.*`.

## Static checks performed

All checks passed against the fetched source:
1. Auth `getUser(token)` present.
2. Caller Authorization header forwarded.
3. All four expected Admin RPC calls present.
4. No service-role secret reference present.
5. Exact-origin CORS check present.
6. Cursor look-ahead handling present.
7. Request body limit present.
8. Strict unknown-body-key rejection present.
9. No `.schema("private")` PostgREST access.

These checks are text/source checks, not TypeScript compilation, Deno type-checking, SQL execution, or integration tests.

## Outstanding work / limitations

- Compile and type-check with the target Supabase Edge Runtime.
- Execute the SQL bridge draft on a disposable Supabase project and test every authorization, pagination, and status transition case.
- Verify RPC function signatures and response serialization against the deployed Supabase/PostgREST version.
- Test CORS preflight and browser calls from the real approved origin.
- Add request correlation IDs and carefully controlled operational logging.
- Decide and implement the minimum verified customer contact fields in Admin detail; current SQL detail RPC returns the customer Auth UUID, not phone/display name.
- Add Android/mobile browser tests.
- Do not connect the current WhatsApp-only static Help Desk UI until OTP and request persistence are tested.
- No KYC, Storage, notifications, assignment workflow, or customer profile update is implemented.

## Release safety

No Edge Function was deployed. No SQL was executed. No Auth, Storage, secrets, or project settings were changed. Production project identity and fresh database plus separate Storage backup confirmations remain outstanding.
