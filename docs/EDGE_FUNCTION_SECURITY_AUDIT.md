# FINEDUCATION INSTITUTE — Edge Function Security Audit

Date: 2026-12-15
Branch: main
Supabase project: jlxyprsbyoxxrzeemlag

## Scope and method
Read the deployed source for the active Edge Functions `save-profile-identity`, `sync-amfi-nav`, and `backfill-amfi-nav` using the Supabase project integration. This is a static source review only. No function was invoked, changed, or redeployed. No database writes were performed.

## Findings

### EF-01 — Wildcard CORS on all three reviewed functions
Severity: Medium (deployment configuration / browser-origin hardening)

All three functions return `Access-Control-Allow-Origin: *`. Their operations require authenticated bearer tokens, but wildcard CORS unnecessarily permits browser requests from arbitrary origins. Before changing this, confirm every legitimate production origin (including the PWA/admin hostnames), then use an explicit allowlist and reject or safely handle unknown Origin values. CORS is not an authentication mechanism and must not replace JWT/RBAC checks.

Affected: save-profile-identity, sync-amfi-nav, backfill-amfi-nav.

### EF-02 — Profile identity persistence is not atomic
Severity: High (sensitive personal data consistency)

`save-profile-identity` first upserts encrypted PAN data into `profile_identity`, then separately upserts profile fields into `profiles`. If the second request fails, the function returns an error while the encrypted PAN record may already have been committed. Use a single database RPC/transaction for both writes, with strict ownership and validation checks, so the operation succeeds or rolls back as a unit. Confirm retention, access policies, key rotation/recovery, and audit requirements before production use.

Positive controls observed: bearer token is validated with Auth; PAN format and consent are checked; AES-GCM uses a random 12-byte IV; the encryption key is required to decode to 32 bytes; plaintext PAN is not returned.

### EF-03 — No visible request throttling or idempotency controls
Severity: Medium

The reviewed profile-identity endpoint has no visible per-user rate limit or idempotency mechanism. Add server-side abuse controls appropriate to the product and ensure repeated submissions do not create inconsistent consent/audit history. Confirm any upstream platform protections before concluding none exist.

### EF-04 — AMFI sync/backfill depend on database objects and service credentials
Severity: High (operational dependency)

Both NAV functions authenticate the caller and check `is_current_user_admin` before using the server secret to write to `schemes` and `nav_history`, then call `refresh_scheme_returns`. Earlier schema inspection found these application objects absent in the inspected public schema. Therefore these functions should be treated as not runtime-verified and likely unable to complete until the schema is restored and validated. Do not execute them as a test against production before backup/restore and schema checks.

### EF-05 — AMFI import needs resilience and data-quality tests
Severity: Medium

The sync function parses the live AMFI NAV file and writes batches of up to 400; the backfill function accepts 1–30 day ranges and batches scheme/NAV writes. A failure after some batches can leave a partial import. Add import-run tracking, explicit retry semantics, source/date validation, duplicate-key handling, and reconciliation tests. Validate the parser against captured official AMFI samples, including header variations and unusual section labels, before relying on its output.

### EF-06 — Delete-account function requires separate review
Severity: High (irreversible account/storage operation)

The separately inspected delete-account function lists at most 1,000 avatar objects before deletion and uses wildcard CORS. Confirm pagination, partial-failure recovery, ownership boundaries, and the intended retention/legal workflow before any production use. Do not test against a real customer account.

## Recommended order
1. Confirm production origins and document the allowlist.
2. Implement a transactional profile identity RPC and verify RLS/grants.
3. Add throttling, audit logging, and safe retry behavior.
4. Restore/verify the required schema only after a restorable DB backup and separate Storage backup are confirmed.
5. Test NAV parsing and import/backfill against a non-production dataset.
6. Review and harden delete-account pagination and partial-failure behavior.
7. Deploy functions only after code review, tests, and environment verification.

## Explicit safety status
- No SQL migration applied.
- No Edge Function source changed or redeployed.
- No production customer data modified or deleted.
- Backup/restore verification and production website-to-Supabase environment mapping remain blockers for production DDL/deployment.

This report records static findings, not a claim that the functions were successfully runtime-tested.
