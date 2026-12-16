# FINEDUCATION INSTITUTE — Existing Edge Functions Security Review

**Review type:** Read-only source review
**Date:** 2026-12-16
**Project inspected:** `jlxyprsbyoxxrzeemlag`
**Status:** Findings documented; no function changed or deployed.

## Scope

Reviewed the currently active Edge Function source for:
- `save-profile-identity` (version 3)
- `delete-account` (version 1)
- `sync-amfi-nav` (version 3)

The review is limited to source-level observations. It is not a penetration test, runtime test, or certification of the project.

## Findings

### F-01 — Wildcard CORS in existing functions

**Observed:** The reviewed functions set `Access-Control-Allow-Origin: *`.

**Risk:** Any website can attempt browser-origin requests. JWT verification and server-side authorization still matter, so wildcard CORS does not itself bypass authentication; however, it unnecessarily broadens browser access and is not the desired default for the customer/admin portal.

**Recommendation:** For new CRM endpoints, use an explicit environment-configured allow-list of production and approved preview origins. Reject unapproved origins for browser access, while handling non-browser clients deliberately. Do not change existing functions without checking their callers and deployment configuration.

### F-02 — Account deletion only handles a single avatar listing page

**Observed:** `delete-account` lists up to 1,000 objects under the user's avatar prefix and removes the returned object names before deleting the Auth user. It does not visibly paginate through additional storage pages or recursively enumerate nested folders.

**Risk:** If a user has more than one page of objects or nested paths, some objects may remain. The function may then delete the Auth identity without completing the intended storage cleanup.

**Recommendation:** Before changing behavior, inventory the avatar path convention and Storage API pagination semantics. Implement complete paginated enumeration and verify all owned objects are removed before deleting the Auth identity. Add synthetic tests for 0, 1, 1,000, and more than 1,000 objects, including nested paths. Define safe retry/recovery behavior.

### F-03 — Profile identity writes are not visibly atomic

**Observed:** `save-profile-identity` upserts encrypted identity data and then separately upserts profile metadata using the service-role client.

**Risk:** If the first write succeeds and the second fails, the request can leave partially updated records. The response is an error, but the earlier write is not automatically rolled back.

**Recommendation:** Move the two writes into a database transaction exposed through a narrowly scoped RPC, or use a carefully designed compensating operation. Add failure-injection tests for each write stage. Keep encryption key material server-side and rotate/version it under a documented process.

### F-04 — Request parsing and payload limits need explicit review

**Observed:** The profile and account deletion functions call `req.json()` without a visible pre-parse body-size limit.

**Risk:** Oversized or malformed bodies can consume unnecessary resources and produce generic server errors.

**Recommendation:** Enforce a small content-length/body-size ceiling, validate content type, handle malformed JSON as 400, and reject unexpected fields. Do not log submitted identity data.

### F-05 — Legacy admin authorization must not be reused for CRM

**Observed:** `sync-amfi-nav` verifies the user token and then calls `public.is_current_user_admin` before using the service-role key to upsert AMFI data.

**Risk:** The CRM's proposed security boundary is active membership in `private.admin_users`. The legacy helper may implement a different role model and must not be assumed equivalent.

**Recommendation:** CRM Admin endpoints must independently verify the JWT and check an active `private.admin_users` membership on every request. Never infer CRM admin access from a profile field, email, or the legacy AMFI helper. Review the AMFI function separately before altering its existing authorization.

### F-06 — Error and logging behavior should be normalized

**Observed:** Functions generally return generic client errors and log selected error messages. The AMFI sync function returns a `detail` field containing a source/database error excerpt.

**Risk:** Upstream or database error text can reveal implementation details to callers.

**Recommendation:** For CRM endpoints, return stable safe error codes only. Keep detailed diagnostics in access-controlled logs, with request IDs and no secrets or customer payloads.

## Priority before CRM launch

1. Implement exact-origin CORS and strict request-size/content-type checks in new CRM functions.
2. Finalize strict per-category payload schemas and sensitive-field rejection.
3. Use separate customer and admin function boundaries.
4. Verify active admin membership from the dedicated private membership table.
5. Ensure status updates and audit events are transactionally consistent.
6. Add idempotency and persistent rate limiting.
7. Run the complete RLS and function security matrix using synthetic data in a disposable test project.
8. Review existing account deletion and profile identity flows as separate change requests; do not silently modify them during CRM work.

## Change log / safety

- Source retrieval only; no Edge Function source changed.
- No function deployed or redeployed.
- No SQL executed and no migration applied.
- No Auth, Storage, secrets, or project settings changed.
- Findings require validation against actual runtime behavior and intended product requirements before remediation.
