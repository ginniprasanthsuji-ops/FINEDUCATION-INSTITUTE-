# Customer Portal Read Adapter — Source Review Checkpoint

**Date:** 2026-12-17  
**Branch:** `main`  
**Status:** Source-level checks only. Not compiled, deployed, or runtime tested.

## Changes

- `docs/code-drafts/customer-portal-client.ts`
  - Added typed customer request list/detail/status-history response shapes.
  - Added `listCustomerRequests()` with page-size bounds (1–50) and opaque cursor validation.
  - Added `getCustomerRequestDetail()` with UUID validation.
  - Shared GET helper obtains the current Supabase session, verifies the user through `auth.getUser(accessToken)`, and sends Bearer + publishable/anon `apikey` headers.
  - Uses `cache: "no-store"`; does not accept or expose a service-role key.
  - Function URL and publishable key are explicit configuration inputs; no project secrets are hard-coded.

- `docs/code-drafts/customer-requests-edge-function.ts`
  - Corrected OPTIONS preflight to advertise GET, POST, OPTIONS.
  - Corrected URL-safe Base64 cursor encoding replacements for plus and slash characters.
  - Existing customer owner filters remain present on both list and detail reads.

- `docs/CUSTOMER_ADMIN_CRM_API_CONTRACT.md`
  - Updated to describe the read adapter source draft and current non-integrated status.

## Static source checks

| Check | Result |
|---|---|
| Customer list adapter exists | PASS |
| Customer detail adapter exists | PASS |
| Auth session token verified with Auth | PASS |
| Publishable/anon key sent as `apikey` | PASS |
| GET requests use no-store cache | PASS |
| CORS preflight allows GET and POST | PASS |
| URL-safe cursor encoding uses plus/slash replacements | PASS |
| Customer owner filter in list query | PASS |
| Customer owner filter in detail query | PASS |
| Service-role key absent from customer function source | PASS |
| Customer-safe status history RPC called | PASS |

These are text/static checks only. They do not prove TypeScript/Deno compilation, SQL/RPC compatibility, browser behavior, CORS behavior against a deployed function, or authorization at runtime.

## Release blockers remain

- Do not connect the adapter to `index.html` yet.
- Do not deploy the Edge Function or execute the review-only SQL.
- Confirm the intended FINEDUCATION Supabase project and verify both database backup and separate Storage object backup first.
- Run SQL/RLS tests in a disposable Supabase project, compile the Deno function, and perform authenticated Customer A/Customer B isolation tests before production release.
