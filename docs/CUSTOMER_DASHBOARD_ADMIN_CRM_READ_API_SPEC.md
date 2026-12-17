# FINEDUCATION INSTITUTE — Customer Dashboard + Admin CRM Read API Specification

**Status:** Review-only implementation specification; customer GET/POST source draft updated, not deployed or runtime-tested.  
**Branch:** `main`  
**Date:** 2026-12-17  
**Depends on:** `CUSTOMER_ADMIN_CRM_API_CONTRACT.md`, `EDGE_FUNCTIONS_IMPLEMENTATION_PLAN.md`, review-only SQL draft.

## 1. Scope

Define the read and admin workflow surface needed after the existing customer OTP + create-request source draft. This document is an implementation contract, not a claim that these endpoints or screens exist.

Two independently authorized Edge Functions remain mandatory:
- `customer-requests`: customer create, list, and own-request detail. GET list/detail routes are now present in the source draft; not deployed or runtime-tested.
- `admin-customer-requests`: admin queue, request detail, status changes, and internal notes. A source draft is present; not deployed or runtime-tested.

Never mix admin privileges into the customer function.

## 2. Customer API

### 2.1 List own requests
`GET /functions/v1/customer-requests?limit=20&cursor=<opaque>`

Authentication:
- Require a Bearer access token.
- Verify with Supabase Auth `getUser(token)`.
- Build a caller-scoped Supabase client using the publishable/anon key and the verified caller's Authorization header.
- Query only `public.customer_requests`; rely on and test owner RLS. Never accept a customer ID or owner filter from the browser.

Pagination:
- Default limit 20; clamp to 1–50.
- Stable keyset cursor uses the last row's `created_at` and `id`, ordered `created_at DESC, id DESC`.
- Encode cursor as opaque base64url JSON and validate both fields server-side. Reject malformed cursor with 422.
- Return `next_cursor: null` when no further rows exist.
- Fetch limit + 1 rows to determine whether another page exists.

Customer list response allow-list:
`id, request_number, category, subject, status, created_at, updated_at`.
Do not return `customer_user_id, assigned_admin_id, internal notes, actor IDs, private storage paths, or raw event rows`.

### 2.2 Own request detail
`GET /functions/v1/customer-requests?id=<uuid>`

- Validate UUID format.
- Query by both request ID and the authenticated user's ownership, or rely on verified owner RLS and return the same 404 for absent/foreign records.
- Return only: `id, request_number, category, subject, details, form_data, status, created_at, updated_at`.
- Return `form_data` only after applying a customer-safe allow-list. Never include internal notes or assignment fields.
- Fetch status history through `public.get_my_customer_request_status_history(uuid)`, which already checks ownership and returns only `event_type, new_status, created_at`.
- Response shape:
```json
{
  "request": {
    "id": "uuid",
    "request_number": "FD-XXXXXXXXXX",
    "category": "sip_registration",
    "subject": "SIP New Registration",
    "details": "Please contact me",
    "form_data": {},
    "status": "submitted",
    "created_at": "timestamp",
    "updated_at": "timestamp"
  },
  "status_history": []
}
```

### 2.3 Method dispatch
- `POST`: existing create-request path only.
- `GET` with no `id`: list.
- `GET` with UUID `id`: own detail.
- `OPTIONS`: exact configured CORS origin only.
- Other methods: 405.
- Require JSON content type for POST only; GET must not parse a body.

## 3. Admin API

Every request must:
1. Verify Bearer token using Supabase Auth `getUser(token)`.
2. Check active membership in `private.admin_users` on that request, not just at login.
3. Return 401 for missing/invalid session and 403 for inactive/non-admin membership.
4. Use caller-scoped Supabase client with verified Admin JWT for the Admin SQL bridge RPCs. Do not use service-role RPC calls for functions relying on `auth.uid()`.
5. Use explicit response projections and stable error codes.

### 3.1 Queue
`GET /functions/v1/admin-customer-requests?status=submitted&category=sip_registration&limit=20&cursor=<opaque>&q=<request_number_prefix>`

- Allowed filters: exact status enum, exact category enum, bounded search prefix on request number only.
- No arbitrary SQL/order/filter expressions from clients.
- Default limit 20, maximum 50.
- Sort by `created_at DESC, id DESC`; use validated keyset cursor.
- Search must be bounded and indexed; do not allow unrestricted full-text scans over customer details.
- Call `public.admin_list_customer_requests(p_status, p_category, p_request_number_prefix, p_limit, p_before_created_at, p_before_id)` through the caller-scoped client. The SQL function validates filters, limits, cursor pairing, and active membership.
- Queue row projection: `id, request_number, category, subject, status, created_at, updated_at, assigned_admin_id`.
- Do not return customer identity details in the queue list. Load them only in the authorized detail view.

### 3.2 Admin detail
`GET /functions/v1/admin-customer-requests?id=<uuid>`

Return:
- Request: `id, request_number, customer_user_id, category, subject, details, form_data, status, assigned_admin_id, created_at, updated_at`.
- Customer contact: obtain only from verified Auth user record by `customer_user_id`; return the minimum required contact fields (verified phone and display name only if explicitly available).
- Call `public.admin_get_customer_request_detail(p_request_id)` through the caller-scoped client. It returns the request projection, admin-only event history (`event_type, old_status, new_status, actor_user_id, created_at`) and internal notes (`id, note, admin_user_id, created_at`).
- The Edge Function may separately retrieve minimum Auth contact fields using the verified Admin API only after its active-admin check; never expose Auth secrets or tokens.
- Never expose Auth secrets, access/refresh tokens, OTP metadata, password hashes, or private Storage URLs.

### 3.3 Status transition
`PATCH /functions/v1/admin-customer-requests?id=<uuid>`

Body:
```json
{ "operation": "set_status", "status": "in_review" }
```
- Reject unknown keys, actor IDs, assignment fields, or arbitrary SQL values.
- Call `public.admin_transition_customer_request(p_request_id, p_new_status)` with the authenticated admin's caller-scoped client, so `auth.uid()` and the SQL active-admin check remain effective. Do not call this RPC through a service-role client that has no caller identity.
- The RPC enforces the transition matrix and writes the status update transactionally; its trigger records the audit event.
- Map invalid transition to 409, not-found to 404, forbidden to 403.

### 3.4 Internal note
`POST /functions/v1/admin-customer-requests?id=<uuid>`

Body:
```json
{ "operation": "add_note", "note": "Customer contacted; awaiting confirmation." }
```
- Validate note length 1–4000 after trimming.
- Call `public.admin_add_customer_request_note(p_request_id, p_note)` through the caller-scoped client.
- The RPC verifies active membership, validates request and note, and derives `admin_user_id` only from `auth.uid()`. Never accept actor IDs from the body.
- Notes are append-only for the browser API: no edit/delete endpoint.
- Never include notes in any customer response.

## 4. Frontend screens

### Customer PWA
- Sign in / OTP verification.
- Help Desk request form.
- My Requests list with request number, category, submitted date, latest status.
- Request detail with submitted summary and customer-safe status timeline.
- Empty, loading, offline, expired-session, rate-limited, and retry states.
- Sign out.
- Keep WhatsApp handoff available as a clearly separate fallback until the backend is tested and activated. Never show a false “submitted” success when only a WhatsApp draft was opened.

### Admin CRM
- Protected route; hiding the link is not security.
- Queue filters: status, category, request-number prefix.
- Request detail: customer contact, submitted form, event history, private notes.
- Status transition controls constrained to the transition matrix.
- Add-note action with confirmation and visible audit timeline.
- Explicit unauthorized, expired-session, empty, loading, and server-error states.
- Do not add public self-registration or a client-side “make me admin” control.

## 5. Authorization and privacy test matrix

| Test | Expected |
|---|---|
| Customer A lists requests | Only A's rows |
| Customer A reads A's request | 200 |
| Customer A reads B's request ID | 404 |
| Customer A submits owner/admin/status fields | 422 |
| Customer API requests admin queue | 403/404; no data |
| Inactive admin calls every admin route | 403 |
| Non-admin manually calls admin route | 403 |
| Admin adds note | Note appears only in admin detail |
| Customer reads own detail after note exists | No note or admin identity |
| Admin uses invalid transition | 409 |
| Customer attempts status mutation | 405/403 |
| Cursor malformed or tampered | 422 |
| Page contains duplicate timestamps | Stable ordering by ID; no duplicate/omitted rows |
| Service-role secret appears in browser bundle/response | Release blocker |
| CORS origin not allow-listed | Rejected |

Also execute all existing SQL/RLS tests, concurrent idempotency tests, and rate-limit boundary tests on a disposable Supabase project.

## 6. Operational controls

- Apply explicit origin allow-list and method-specific CORS headers.
- Enforce request-body limits before JSON parsing; cap GET query-string lengths.
- Add API/WAF limits in addition to the SQL per-user create limit.
- Do not log request details, phone numbers, form values, notes, tokens, or raw SQL errors.
- Add correlation/request IDs and safe error codes.
- Define retention and deletion rules before production launch.
- Ensure private schema is not exposed through Supabase Data API; verify grants and effective RLS with actual customer/admin JWTs.
- Ensure no customer API returns private event actor identifiers or admin notes.
- Add monitoring for repeated 401/403/422/429 and server failures without logging personal data.

## 7. Known schema limitations and decisions

- Current schema has no customer display-name field. Prefer verified Auth user metadata only if its provenance and update flow are controlled; otherwise collect display name in a separately reviewed profile table. Do not trust arbitrary body-supplied names.
- No admin assignment workflow is included yet. Although the table has `assigned_admin_id`, do not expose assignment changes until a dedicated audited operation and authorization policy are specified.
- No file upload/KYC, notification delivery, or customer profile editing is included.
- Customer request form data is currently limited to the exact Help Desk fields; any new field requires synchronized frontend, Edge Function, SQL, API contract, and tests.

## 8. Release gates

No production activation until all are true:
- Intended Supabase project ID explicitly confirmed.
- Fresh database backup and separate Storage-object backup/export confirmed.
- SQL draft successfully applied and tested in disposable project.
- Effective grants, exposed schemas, RLS, and RPC execution permissions verified.
- Customer and admin Edge Functions compiled, deployed to disposable project, and runtime-tested.
- Browser app bundled and tested on Android/mobile and desktop.
- SMS provider/Auth settings verified with real OTP test accounts.
- Customer A/B isolation, admin authorization, status transition, notes privacy, idempotency, and rate-limit tests pass.
- Production release is explicitly approved.

**Current truth:** Customer and Admin Edge Function source drafts now cover the specified API routes, but neither has been compiled, deployed, or runtime-tested. No dashboard screen, SQL migration, Auth setting, or Storage policy was changed by these source drafts.
