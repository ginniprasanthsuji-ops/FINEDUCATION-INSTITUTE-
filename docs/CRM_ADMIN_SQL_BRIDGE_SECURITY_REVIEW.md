# CRM Admin API — SQL Bridge and Authorization Gap Review

**Status:** Review-only security finding; no SQL executed.  
**Date:** 2026-12-17  
**Branch:** `main`

## Finding

The current SQL draft intentionally:
- revokes client-role access to `private.admin_users`, `private.customer_request_events`, and `private.customer_request_admin_notes`;
- grants no direct table access to those private tables;
- expects the Admin Edge Function to verify membership and use server-side credentials for private reads.

The Admin API specification also requires the `private` schema to remain outside the Supabase Data API exposed-schema list. Under that configuration, a normal `supabase-js` PostgREST query such as `.schema("private").from("admin_users")` is not a valid implementation path merely because the caller has a service-role key. Service role bypasses RLS but does not make a non-exposed schema available through PostgREST.

Therefore, the Admin Edge Function must not be implemented by directly querying `private.*` through PostgREST while `private` remains unexposed.

## Required safe design

The review-only SQL draft now contains narrowly scoped SECURITY DEFINER bridge functions in `public` that:
1. Derive the actor only from `auth.uid()`.
2. Check `private.is_active_admin()` inside every function.
3. Return only the exact columns needed for a given operation.
4. Never accept an admin user ID or actor ID from the caller.
5. Keep internal notes out of customer-facing functions.
6. Use a fixed safe `search_path`, fully qualified object names, and explicit EXECUTE grants.
7. Reject unauthorized calls with SQLSTATE `42501`.

Functions now present in the review-only SQL draft:
- `public.admin_list_customer_requests(...)`: validated status/category filters, bounded request-number prefix, stable keyset pagination, safe queue projection.
- `public.admin_get_customer_request_detail(p_request_id uuid)`: request detail plus event history and internal notes, admin-only.
- `public.admin_add_customer_request_note(p_request_id uuid, p_note text)`: derives admin ID from `auth.uid()`, checks request existence and active membership, inserts append-only note.
- Keep `public.admin_transition_customer_request(p_request_id, p_new_status)`; it already checks active membership and derives the actor from `auth.uid()`.

The Edge Function should use a caller-scoped client carrying the verified admin Bearer token to call these RPCs. Do not use service-role RPC calls for functions that rely on `auth.uid()`, because the service-role request does not represent the authenticated admin caller.

## Additional correction

The current Admin API specification's phrase “use service-role client server-side” for note insertion is too broad. Prefer the dedicated `public.admin_add_customer_request_note` SECURITY DEFINER RPC with caller identity, and do not grant direct private-table access to the Edge Function through a generic PostgREST path.

## Required tests

- Authenticated non-admin calling each bridge RPC receives 42501.
- Inactive admin receives 42501 immediately after deactivation.
- Active admin queue/detail/note calls work only for authorized JWT.
- Note author is always `auth.uid()`, regardless of extra body fields.
- Customer cannot call admin bridge functions successfully.
- Customer detail/status history never returns admin notes or actor IDs.
- RPC execute grants are absent for PUBLIC and anon and present only for authenticated.
- `private` remains absent from Data API exposed schemas.
- No broad generic SQL execution or caller-controlled table/column/order parameters exist.

## Release boundary

This is a source/design update only. The three bridge RPCs are now present in the review-only SQL draft, alongside the pre-existing status-transition RPC. No SQL was executed, no Edge Function was deployed, and no disposable-project runtime test was performed. The production project and backup confirmation gates remain unresolved.
