# FINEDUCATION INSTITUTE — Customer/Admin Edge Functions Implementation Plan

**Status:** Review-ready implementation plan; not deployed.
**Branch:** `main`
**Date:** 2026-12-16
**Depends on:** `CUSTOMER_ADMIN_CRM_API_CONTRACT.md`, CRM backend design, review-only SQL draft, RLS test plan.

## 1. Repository and project inspection findings

Read-only inspection of Supabase project `jlxyprsbyoxxrzeemlag` found these active functions:

- `backfill-amfi-nav` — JWT verification enabled.
- `sync-amfi-nav` — JWT verification enabled.
- `save-profile-identity` — JWT verification enabled.
- `delete-account` — JWT verification enabled.

The existing functions use Deno Edge Runtime and `@supabase/supabase-js@2`. Existing server functions retrieve the caller with `auth.getUser(token)`; privileged functions also read server-side secret configuration. This is useful runtime evidence, but their business logic and authorization helpers are not to be copied blindly.

Important compatibility warning: the existing `sync-amfi-nav` calls `public.is_current_user_admin`, while the CRM architecture requires active membership in `private.admin_users`. The CRM must not treat an older admin RPC/profile flag as proof of CRM authorization. Use a dedicated, server-verified active-membership check.

The current CRM schema is only a review draft. The live project inspection previously found no CRM tables. Therefore, deploying request-handling functions now would create non-working endpoints or encourage unsafe fallback behavior.

## 2. Proposed function boundaries

Prefer two separately authorized functions rather than one function with mixed customer/admin access:

### A. `customer-requests`

- `POST`: create a request for the authenticated user.
- `GET`: list only that authenticated user's requests; cursor pagination.
- `GET ?id=...`: read only an owned request and explicitly customer-safe status history.
- Derive owner ID exclusively from the verified JWT user.
- Reject any body-supplied owner, status, assigned admin, internal note, event actor, or admin flag.
- Validate category-specific `form_data` using strict allow-lists.
- Reject sensitive keys and values intended for PAN, Aadhaar, bank account/IFSC, OTP, password, full folio, or document contents.
- Apply body-size limits, rate limits, and idempotency before insert.
- Use a caller-scoped Supabase client for customer operations where possible; never use service role as a substitute for ownership checks.

### B. `admin-customer-requests`

- Require a verified JWT and a positive active-membership check against `private.admin_users` on every request.
- `GET`: filtered, paginated queue.
- `GET ?id=...`: request details, internal event history, and private notes.
- `PATCH`: allow only status transition operation; validate transition matrix server-side and append audit event atomically.
- `POST`: append internal note; never return notes from customer endpoints.
- Reject client-supplied actor IDs and membership claims.
- Use the caller-scoped Supabase client carrying the verified admin JWT to call the `public.admin_list_customer_requests`, `public.admin_get_customer_request_detail`, `public.admin_transition_customer_request`, and `public.admin_add_customer_request_note` SECURITY DEFINER RPCs. Each RPC independently checks `private.is_active_admin()` and derives the actor from `auth.uid()`.
- Do not query `private.*` through PostgREST while `private` is not exposed. Do not use service-role RPC calls for these operations because they would not preserve the caller's `auth.uid()`.

## 2E. Customer GET read routes — review-only source update

The source draft at `docs/code-drafts/customer-requests-edge-function.ts` now has:
- `GET` without `id`: own-request list, allow-listed projection, limit + 1 look-ahead, opaque base64url cursor.
- `GET?id=<uuid>`: own-request detail and customer-safe status history RPC.
- Both direct reads explicitly filter by the verified `auth.getUser(token)` user ID in addition to owner RLS. This is intentional because the review SQL policy also permits active admins to read the table; the customer API must not inherit that broader access when an admin token is accidentally used.
- Existing `POST` create flow and UUID idempotency header remain intact.
- CORS now permits GET, POST, OPTIONS.

Static source checks passed for owner filters, safe projection, customer-safe history RPC, cursor validation, limit + 1 pagination, retained POST idempotency, and absence of service-role usage. These are source checks only; no TypeScript/Deno compile, SQL execution, deployed Edge Function, or browser/API runtime test has been performed.

## 2C. Admin SQL bridge RPCs — review-only draft

The companion SQL draft now includes:
- `public.admin_list_customer_requests`: bounded filters, request-number prefix, limit, and stable keyset cursor.
- `public.admin_get_customer_request_detail`: admin-only request detail, event history, and internal notes.
- `public.admin_add_customer_request_note`: append-only note insertion; actor comes from `auth.uid()`.
- `public.admin_transition_customer_request`: existing audited status transition.

All four require an authenticated caller and active `private.admin_users` membership inside SQL. The Edge Function must pass through the verified caller JWT when invoking them. They remain review-only and unexecuted. See `CRM_ADMIN_SQL_BRIDGE_SECURITY_REVIEW.md`.

## 2A. Exact mapping from the current Help Desk form

The existing `index.html` form is still WhatsApp-only. Its visible option labels must be mapped server-side to the canonical database categories; do not persist the display label as an arbitrary category.

| Existing form option prefix | Canonical category | `form_data` keys |
|---|---|---|
| Complaint | `complaint` | `{}` |
| New Service Request | `service_request` | `{}` |
| Order Status Enquiry | `order_enquiry` | `{}` |
| Income Tax Filing | `itr_support` | `itrYear, itrIncome` |
| SIP New Registration | `sip_registration` | `sipNewFund, sipAmount, sipDate, sipDuration` |
| SIP Start | `sip_start` | `sipFundName, sipLastFour, sipStartMonth, sipStartAmount` |
| SIP Pause | `sip_pause` | `sipFundName, sipLastFour, sipPauseMonth, sipPauseReason` |
| SIP Date Change | `sip_date_change` | `sipFundName, sipLastFour, sipCurrentDate, sipNewDate, sipEffectiveMonth` |
| SIP Top-up | `sip_topup` | `sipFundName, sipLastFour, sipCurrentAmount, sipNewAmount, sipEffectiveMonth` |
| SIP Doubts & Enquiry | `sip_enquiry` | `{}` |

For a persisted request, map the display label to the canonical category, the user-entered message to `details`, and a short fixed label to `subject`. Do not put the form's mobile number or full name into free-text details. Customer identity must come from verified Supabase Auth; use the verified Auth phone/profile only after the app has a real OTP session. The current static form has no Auth session and must remain WhatsApp handoff until OTP is implemented.

The review-only Edge Function source draft validates mandatory SIP/ITR keys and basic amount/month/date formats, and omits optional blank fields. The current companion SQL draft also defines a separate `private.validate_required_customer_request_fields()` trigger for required SIP/ITR fields, SIP amount bounds, month formats, and SIP date bounds. These checks are present in source but remain unexecuted and runtime-unvalidated; review and disposable-project testing are still required before migration.
## 2B. Review-only browser OTP + create-request adapter

A browser client draft is stored at `docs/code-drafts/customer-portal-client.ts`. It is deliberately outside the deployed website and is not connected to `index.html`.

It provides:
- Indian phone normalization to E.164 and SMS OTP request via `auth.signInWithOtp({ phone })`.
- SMS OTP verification via `auth.verifyOtp({ phone, token, type: 'sms' })`, followed by `auth.getUser()` to confirm the active identity.
- UI-label to canonical request-category mapping for all ten Help Desk choices.
- Category-specific allow-listing of the six current SIP/ITR dynamic form groups; optional blank fields are omitted.
- Customer request creation via `functions.invoke('customer-requests', ...)` with an `Idempotency-Key` header.
- No client-supplied user ID, phone number, or display name in the request payload; the Edge Function derives ownership from the verified JWT.
- Customer sign-out via Supabase Auth.

Before this draft can be integrated, configure the verified project's URL and publishable key in the browser build, confirm the SMS provider/template and Auth phone settings, deploy and test the customer Edge Function in a disposable project, and execute the SQL/RLS test matrix. Never put a service-role key in browser code.

Limitations: the current database schema does not persist the typed display name; the adapter intentionally does not pretend that it does. It does not implement customer request listing/detail or Admin CRM. It has not been compiled, browser-tested, or connected to a live Supabase project.

## 2D. Review-only Admin Edge Function source draft

A first source draft now exists at `docs/code-drafts/admin-customer-requests-edge-function.ts`.

It implements:
- Verified Bearer JWT using Supabase Auth `getUser(token)`.
- Exact-origin CORS allow-list and method-specific handling.
- Admin queue with status/category/prefix filters and cursor pagination.
- Admin request detail via `admin_get_customer_request_detail`.
- Status changes via caller-scoped `admin_transition_customer_request`.
- Append-only notes via caller-scoped `admin_add_customer_request_note`.
- No service-role secret and no direct PostgREST access to `private.*`.
- Body/query size limits, strict body-key checks, and stable error responses.

This source is not deployed, compiled, or runtime-tested. It depends on the review-only SQL bridge RPCs and must first be tested on a disposable project. The customer detail API still needs an explicit product decision on whether/how to expose verified customer contact fields to Admins; the current SQL bridge returns the customer Auth UUID only.

## 3. Required shared implementation controls

1. Parse and validate the Authorization header; reject missing or malformed Bearer tokens.
2. Resolve the user with Supabase Auth `getUser(token)`; do not decode JWT claims without verification.
3. Use explicit method and content-type checks.
4. Set a configured, exact-origin CORS allow-list before release. Do not assume wildcard CORS is acceptable for the customer portal.
5. Limit request body size before JSON parsing; handle invalid JSON safely.
6. Use category-specific Zod-equivalent runtime validation (or small explicit validators if no dependency is approved).
7. Return stable error codes without SQL text, stack traces, tokens, or personal data.
8. Add structured logs using request IDs only; never log request bodies, OTPs, identity numbers, notes, or uploaded document data.
9. Add rate limiting and idempotency backed by database constraints/records, not process memory.
10. Ensure admin status changes and audit events occur in one database transaction/RPC.
11. Keep service-role keys in Edge Function secrets only; never put them in the frontend.
12. Use explicit response allow-lists. Never serialize raw database rows to customers.

## 4. Database prerequisites before function implementation

The review-only SQL draft must be revised and tested before deployment:

- Strict category-specific `form_data` key allow-lists and value constraints.
- Explicit rejection of sensitive keys and unexpected nested payloads.
- Database-enforced status transition matrix and append-only audit events.
- A customer-safe status history RPC/view that cannot expose private events or actor metadata.
- Confirm `private` schema is not exposed through the Data API; verify grants and API-exposed schemas.
- Verify customer ownership RLS, active-admin authorization, and no anonymous access.
- Review the updated SQL draft's idempotency, per-user rate-limit, required-field and payload validation logic; verify it by executing the full matrix on a disposable project.
- Confirm all referenced tables, constraints, indexes, functions, and grants exist in the intended target project.

Do not use the historical SIP restore migration as a substitute for this CRM schema.

## 5. Security test matrix

| Test | Expected result |
|---|---|
| No Authorization header | 401 |
| Malformed/expired token | 401 |
| Customer A creates request | Owner is set to A from verified token |
| Customer submits owner ID for B | Field rejected; no record for B |
| Customer A lists requests | Only A's records |
| Customer A reads B's request ID | 404 |
| Customer sends status/admin/note fields | 422 |
| Unknown category or unknown form key | 422 |
| PAN/Aadhaar/bank/OTP/password/full-folio key | 422 |
| Oversized body or invalid JSON | 413/400 |
| Repeated idempotency key with same payload | Same logical result; no duplicate |
| Repeated idempotency key with different payload | 409 |
| Non-admin calls admin function | 403 |
| Inactive admin calls admin function | 403 |
| Admin changes status using allowed transition | Success + one audit event |
| Admin attempts forbidden transition | 409; no status/event mutation |
| Customer response queried after admin note | Note absent |
| Customer tries to access private event table | Denied |
| Service-role key searched in frontend assets | No match |
| CORS request from unapproved origin | Browser access not allowed |
| Rate limit exceeded | 429 |

Run these tests only in a disposable test project or isolated test database with synthetic users and records.

## 6. Deployment sequence and hard gates

1. Confirm the intended FINEDUCATION production project ID.
2. Confirm a fresh database backup and a separate Storage object backup.
3. Finalize and peer-review the CRM SQL; apply it first to a disposable test project.
4. Run the complete RLS and database test matrix.
5. Implement functions against the verified schema and existing Deno conventions.
6. Run function-level tests with synthetic customer/admin identities.
7. Deploy to a test project and verify JWT, CORS, ownership, admin membership, audit, and error behavior.
8. Only after explicit release approval, deploy to production and run smoke tests.

**Do not deploy or execute SQL against `jlxyprsbyoxxrzeemlag` based only on this document.** The production-project identity and database + Storage backup gates remain unconfirmed.

## 7. Current implementation status

- Existing Edge Functions inspected read-only.
- A review-only customer-create Edge Function source draft is stored at `docs/code-drafts/customer-requests-edge-function.ts`; it is not in the deployable `supabase/functions/` directory and has not been deployed.
- A review-only browser OTP/create-request adapter draft is stored at `docs/code-drafts/customer-portal-client.ts`; it is not imported by `index.html` and has not been compiled or browser-tested.
- No live Edge Function created, overwritten, or deployed for CRM.
- No database migration or SQL executed.
- No Auth, Storage, secrets, or production settings changed.
- The draft supports authenticated POST creation only; customer list/detail and Admin CRM endpoints remain future work.
- Current Help Desk remains a WhatsApp enquiry handoff; customer persistence and Admin CRM are not live.
