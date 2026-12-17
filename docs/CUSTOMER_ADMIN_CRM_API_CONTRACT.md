# FINEDUCATION INSTITUTE — Customer App ↔ Admin CRM API Contract

**Status:** Architecture contract / implementation checklist only. Not deployed.
**Branch:** `main`
**Date:** 2026-12-16
**Related review artefacts:**
- `docs/CUSTOMER_REQUESTS_ADMIN_CRM_BACKEND_DESIGN.md`
- `docs/sql-drafts/customer_requests_admin_crm_review_only.sql`
- `docs/sql-drafts/customer_requests_admin_crm_rls_test_plan.md`

## 1. Security boundary

- Customer identity comes from Supabase Auth. Every customer endpoint requires a valid access token; the server derives the user ID from the verified token and never trusts a client-supplied owner ID.
- Admin endpoints require both a valid authenticated user and an active row in `private.admin_users`. Hiding an Admin UI link is not authorization.
- Supabase service-role credentials remain server-side only. Never include them in HTML, JavaScript bundles, PWA assets, logs, or browser network responses.
- The browser must not write status, assignment, internal notes, audit events, or admin membership directly.
- Do not collect PAN, Aadhaar, bank account details, passwords, OTP values, or full folio numbers in request fields.
- Current static Help Desk remains WhatsApp handoff until the authenticated backend is actually implemented and tested.

## 2. Authentication

### Customer
1. Customer enters mobile number.
2. Supabase Auth sends OTP through its configured provider.
3. Customer submits OTP to Supabase Auth; OTP is never stored by this application.
4. Frontend keeps the returned session using the approved Supabase client session strategy.
5. Every protected request sends the access token as a Bearer token.

### Admin
1. Admin signs in through the same trusted identity provider or an explicitly configured admin auth route.
2. Server verifies the access token.
3. Server checks active membership in `private.admin_users`.
4. If membership is absent or inactive, return 403; never infer admin from a profile field or email address alone.

## 3. API operations

All routes below are proposed Edge Function/API contracts, not existing endpoints.

| Method + route | Role | Purpose |
|---|---|---|
| POST `/customer-requests` | Customer | Create a request via `public.create_customer_request` with a UUID idempotency key |
| GET `/customer-requests` | Customer | List only own requests; cursor pagination |
| GET `/customer-requests/{id}` | Customer | Read own request and customer-visible status |
| GET `/admin/requests` | Admin | Filter/search/paginate all requests |
| GET `/admin/requests/{id}` | Admin | Read request, event history, internal notes |
| PATCH `/admin/requests/{id}/status` | Admin | Apply an allowed status transition |
| POST `/admin/requests/{id}/notes` | Admin | Add an internal note |

No anonymous route may list, retrieve, or mutate customer requests.

## 4. Create request contract

### Request body
```json
{
  "category": "sip_registration",
  "subject": "New SIP registration enquiry",
  "details": "Please contact me about starting a monthly SIP.",
  "form_data": {
    "sipAmount": 1000,
    "sipDate": "5",
    "sipDuration": "5–10 సంవత్సరాలు"
  }
}
```

The example is sample data only. Send a client-generated UUID in the `Idempotency-Key` HTTP header. The authenticated user ID is taken from the verified token, not this body.

### Server validation
- Allow-list categories: `complaint`, `service_request`, `order_enquiry`, `itr_support`, `sip_registration`, `sip_start`, `sip_pause`, `sip_date_change`, `sip_topup`, `sip_enquiry`.
- Trim and length-check subject/details; reject empty or oversized values.
- Validate each category's form fields against a category-specific schema. Reject unknown keys rather than accepting arbitrary JSON.
- Reject identity/payment secrets and sensitive fields, including PAN, Aadhaar, bank account/IFSC, OTP, password, full folio, and uploaded document contents.
- Call `public.create_customer_request(...)` only after server-side Bearer-token verification; the database derives the owner from `auth.uid()` and does not accept a client-supplied owner ID.
- The current review-only SQL draft includes a durable per-user idempotency key and atomic create RPC. Reusing the same key returns the original request instead of creating a duplicate.
- The RPC also applies a basic database limit of 5 new requests per customer per 10-minute window. Keep an Edge Function/WAF-level limit as an additional abuse-control layer.
- Set owner ID, request number, initial status, timestamps, and audit event on the server/database.
- Return only request ID, request number, category, subject, status, and timestamps needed by the customer UI.

## 4A. Current Help Desk form adapter mapping

The existing `index.html` Help Desk form currently submits to WhatsApp; it does not call this API. When an authenticated customer adapter is implemented, map the selected UI label to exactly one canonical category:

| Current Help Desk option prefix | API category |
|---|---|
| Complaint | `complaint` |
| New Service Request | `service_request` |
| Order Status Enquiry | `order_enquiry` |
| Income Tax Filing | `itr_support` |
| SIP New Registration | `sip_registration` |
| SIP Start | `sip_start` |
| SIP Pause | `sip_pause` |
| SIP Date Change | `sip_date_change` |
| SIP Top-up | `sip_topup` |
| SIP Doubts & Enquiry | `sip_enquiry` |

For the API payload, use the selected option's readable label as a short `subject`, the customer's problem/request text as `details`, and only non-empty dynamic controls as `form_data`. Exact current dynamic field names:

- New SIP: `sipNewFund`, `sipAmount`, `sipDate`, `sipDuration`.
- SIP Start: `sipFundName`, `sipLastFour`, `sipStartMonth`, `sipStartAmount`.
- SIP Pause: `sipFundName`, `sipLastFour`, `sipPauseMonth`, `sipPauseReason`.
- SIP Date Change: `sipFundName`, `sipLastFour`, `sipCurrentDate`, `sipNewDate`, `sipEffectiveMonth`.
- SIP Top-up: `sipFundName`, `sipLastFour`, `sipCurrentAmount`, `sipNewAmount`, `sipEffectiveMonth`.
- ITR: `itrYear`, `itrIncome`.
- Other categories: empty `form_data` until category-specific fields are designed.

Do not pass the typed mobile number as a trusted identity field. The backend must use the verified Supabase Auth user ID and, where needed, the phone number from the verified Auth user record. The current form's name/mobile inputs are not yet persisted by the SQL schema. Decide and document any customer display-name storage separately before implementation; never trust a client-supplied user ID.

The Edge Function draft accepts the canonical `category`, `subject`, `details`, and `form_data` contract. The review-only browser adapter now includes authenticated `listCustomerRequests()` and `getCustomerRequestDetail()` read helpers in `docs/code-drafts/customer-portal-client.ts`. It obtains the current Supabase session, verifies the user with `auth.getUser(accessToken)`, and sends the Bearer token plus publishable/anon `apikey` to the exact customer function URL. The static form remains WhatsApp-only; the adapter is not imported by `index.html`.

## 5. Customer read model

Customer responses must be a deliberate allow-list:
- request ID and request number
- category, subject, submitted details
- customer-safe form fields only
- customer-visible status
- created/updated timestamps
- customer-visible status updates, if and when the dedicated read endpoint is implemented

Never return:
- internal admin notes
- admin membership data
- private event metadata or internal actor identifiers
- service-role data, private Storage paths, signed URLs, or other customers' records

The review-only SQL draft now defines `public.get_my_customer_request_status_history(uuid)`. It returns only event type, new status, and timestamp after checking request ownership. Do not expose the private event table directly to customers.

## 6. Admin request workflow

Suggested status transitions:
- `submitted` → `in_review` or `closed`
- `in_review` → `waiting_for_customer`, `resolved`, or `closed`
- `waiting_for_customer` → `in_review` or `closed`
- `resolved` → `closed`
- `closed` → no transition by default; reopen only through a dedicated audited operation

Every transition records old status, new status, actor, request ID, and timestamp. The final implementation must enforce the transition matrix server-side; a UI dropdown alone is not enforcement.

Internal notes:
- Admin-only read/write.
- Never included in customer API responses or customer notifications.
- Note creation records the authenticated admin ID and timestamp.
- No hard-delete operation in the browser.

## 7. Error responses

Use stable machine-readable codes and safe messages:
- `401 unauthenticated`
- `403 forbidden`
- `404 not_found` (also use for another customer's request to avoid confirming its existence)
- `409 idempotency_conflict` or invalid transition
- `422 validation_error`
- `429 rate_limited`
- `500 internal_error` with no SQL, secrets, stack traces, or personal data

## 8. KYC upload is a separate future project

Do not enable uploads as part of this API contract. Before enabling KYC:
- Confirm private bucket and owner-bound Storage policies.
- Validate actual file signature/MIME, file count, and upload size.
- Compress images and verify the resulting file is <= 1 MB; reject if compression cannot meet the limit.
- Scan for malware or document a compensating control.
- Use short-lived signed access only after authorization.
- Define retention, deletion, audit, and admin access rules.
- Never send identity documents through WhatsApp or public URLs.

## 9. Frontend integration sequence

1. Add customer OTP sign-in and session handling.
2. Keep current Help Desk UI, but switch submission to the authenticated API only after backend tests pass.
3. Add request number and status display in the customer dashboard.
4. Build a separate protected Admin CRM route with server-enforced admin authorization.
5. Add queue filters, request detail, status transition controls, and internal notes.
6. Add notification delivery only after consent, templates, retry rules, and secret handling are reviewed.
7. Keep KYC upload disabled until its separate security acceptance checklist passes.

## 10. Release acceptance gates

- Customer A cannot list/read Customer B's requests.
- A client cannot spoof customer owner ID, status, assignment, or admin role.
- Admin access is denied for inactive/non-admin accounts even if they manually call endpoints.
- Invalid category payloads, sensitive keys, oversized bodies, and repeated submissions are handled safely; duplicate idempotency keys must return the original request.
- Database request creation is limited to 5 new requests per customer per 10-minute window; verify the additional API/WAF limit.
- Status transitions are validated and audited server-side.
- Internal notes never appear in customer responses.
- No service-role key or private Storage object URL is exposed to the browser.
- All RLS tests pass in a disposable non-production Supabase project.
- Target project identity and both database + Storage object backups are verified before any production change.

## 11. Current status

This contract is documentation only. Customer list/detail browser adapter source drafts and matching GET Edge Function source are now present, but they are not connected to `index.html`, deployed, compiled, or runtime tested. No Auth settings, database objects, Storage policies, customer persistence, Admin CRM, or KYC upload have been enabled in production. The SQL remains a review-only draft. It now specifies an idempotency table, atomic create RPC, and basic per-user database rate limit, but none have been executed or runtime-validated. The production project and backup gates remain unresolved.
