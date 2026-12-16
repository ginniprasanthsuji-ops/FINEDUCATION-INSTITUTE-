# FINEDUCATION INSTITUTE — Customer Requests & Admin CRM Backend Design

**Status:** Architecture proposal only — NOT SQL, NOT applied, NOT production-ready.  
**Branch:** `main`  
**Date:** 2026-12-16

## 1. Current verified boundary

- The current customer Help Desk is a static website form that prepares a WhatsApp message for the customer to review and send.
- It does not persist requests, authenticate customers, provide request tracking, or provide an Admin CRM.
- The repository contains `supabase/migrations/20261215000000_restore_fineducation_schema.sql`. That is a historical SIP / mutual-fund recovery migration; it is not the Customer Requests / Admin CRM schema. Do not treat it as the CRM migration or apply it as a substitute.
- No new database objects, Auth settings, Storage policies, Edge Functions, or live SQL have been changed by this design.

## 2. Proposed minimum data model

### `public.customer_requests`
- `id`: UUID primary key, generated server-side.
- `customer_user_id`: UUID, NOT NULL, references `auth.users(id)`.
- `request_number`: server-generated human-readable reference; unique.
- `category`: constrained enum/text allow-list: complaint, service_request, order_enquiry, itr_support, sip_registration, sip_start, sip_pause, sip_date_change, sip_topup, sip_enquiry.
- `subject`: short optional text, length-limited.
- `details`: text, length-limited; display as untrusted text, never HTML.
- `form_data`: JSONB allow-listed, category-specific non-sensitive fields only. Reject unknown keys and cap serialized size.
- `status`: server-controlled allow-list: submitted, in_review, waiting_for_customer, resolved, closed.
- `created_at`, `updated_at`: server timestamps.

Do not store PAN, Aadhaar, full folio numbers, bank account details, card details, OTPs, passwords, or identity-document images in request details or JSONB.

### `private.admin_users`
- `user_id`: UUID primary key, references `auth.users(id)`.
- `created_at`: server timestamp.
- Provision only through a trusted operator / service-role process after verifying the person's identity and authorization. Never let a browser client insert or update its own admin membership.

### `private.customer_request_events`
- Append-only audit history: request id, actor user id, event type, old/new status where appropriate, timestamp.
- No customer-facing direct writes. Create events through trusted database functions or server-side Edge Functions.

### Optional later: `private.customer_request_admin_notes`
- Separate internal notes from customer-visible details.
- Admin-only read/write. Never return internal notes through customer-facing request APIs.

## 3. Authentication and authorization

1. Customer sign-in must use Supabase Auth OTP with verified phone authentication. The UI must clearly distinguish a real authenticated session from the existing enquiry-only WhatsApp handoff.
2. Customer request creation must derive `customer_user_id` from `auth.uid()`; never trust a user id supplied by the browser.
3. Customers may read only their own requests. Customers must not directly update status, ownership, request number, timestamps, or admin notes.
4. Admin access must be checked against `private.admin_users` through a narrowly scoped SECURITY DEFINER helper with a fixed safe `search_path`. Do not rely on a client-editable `profiles.role` value.
5. Enable RLS on every exposed table. Revoke broad grants first; grant only the operations required. Test both anon and authenticated roles, including cross-user access attempts.
6. Service-role keys must remain server-side in Edge Function secrets. Never place them in HTML, JavaScript bundles, GitHub Pages, or browser storage.

## 4. API / workflow outline

- Customer: authenticate → submit category-specific request → server validates allow-listed fields → create request → return reference number.
- Customer dashboard: query own requests only; display status and safe customer-visible updates.
- Admin CRM: authenticated admin session → server/RLS authorization → queue, filters, request detail, status updates, internal notes, event history.
- Every status transition must be validated server-side and recorded in the audit event table.
- Rate-limit submissions and OTP attempts; add idempotency protection to prevent duplicate submissions.
- Do not send customer PII to analytics or logs. Redact phone numbers and request details in operational logs.

## 5. KYC document handling — separate gated phase

Do not enable KYC upload in the CRM until all of the following exist and are tested:
- Private Storage bucket; no public object URLs.
- RLS/storage policies binding each object to its authenticated owner and approved admin access.
- Server-side MIME/type and file-signature checks, file-size limits, malware scanning or a documented compensating control.
- Image/PDF processing that produces a verified output no larger than 1 MB without silently damaging document readability.
- Short-lived signed access, access audit, retention/deletion schedule, and documented consent.
- No document contents in WhatsApp, public pages, browser logs, or analytics.

The existing public `featured-posters` bucket is not suitable for KYC. The private `avatars` bucket is also not automatically suitable for KYC.

## 6. Migration sequencing — proposal, not executable SQL

1. Confirm the exact Supabase project ref is the intended FINEDUCATION production backend.
2. Verify a fresh database backup and separately verify a Storage object backup, including private `avatars` objects.
3. Reconcile the full migration ledger against the repository; do not replay historical migrations blindly.
4. Review a new forward-only CRM migration independently from the historical SIP recovery migration.
5. Apply to a non-production environment first; test RLS as anon, customer A, customer B, and admin.
6. Obtain explicit approval for production application after test evidence and rollback plan are reviewed.

## 7. Acceptance tests required before release

- Anonymous user cannot create, list, or read requests.
- Customer A cannot read or modify Customer B's requests.
- Customer cannot set another owner's id or promote themselves to admin.
- Customer cannot alter status, request number, audit events, or internal notes.
- Admin can view and process requests only after server-verified admin membership.
- Invalid category, unknown JSON keys, oversized text, and malformed values are rejected.
- Duplicate submissions are handled idempotently.
- Logs and error responses do not expose secrets or sensitive identity data.
- Existing SIP Research, PWA manifest, service worker, and WhatsApp enquiry handoff remain functional.

## 8. Outstanding production gate

The Supabase project `jlxyprsbyoxxrzeemlag` was inspected read-only, but the user has not yet explicitly confirmed that it is the intended FINEDUCATION production backend. A completed database backup and a separate Storage object backup have also not been confirmed. Therefore no live SQL or storage/auth changes are authorized by this design.


## 12. Review-only implementation drafts added on 2026-12-16

- `docs/sql-drafts/customer_requests_admin_crm_review_only.sql`: draft schema, grants, RLS policies, admin membership helper, and request event trigger. It is deliberately outside `supabase/migrations/` and has not been executed.
- `docs/sql-drafts/customer_requests_admin_crm_rls_test_plan.md`: positive and negative tests for customer isolation, admin-only access, column grants, and audit events.
- These files are review artefacts only. They do not make the customer form persistent and do not create a live Admin CRM.
- Before applying any reviewed SQL, confirm the target project and verify both a database backup and a separate Storage object backup; then reconcile the draft with the actual schema and migration ledger and test in non-production.
