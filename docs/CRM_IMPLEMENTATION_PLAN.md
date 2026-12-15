# FINEDUCATION INSTITUTE — CRM Implementation Plan

Status: architecture and migration planning only. No production schema changes, data writes, or Finance App removals are authorized by this document.

## 1. Product boundary

The existing FINEDUCATION INSTITUTE website and customer PWA remain the public product. The CRM is an additive, authenticated staff/admin workspace in this same repository and deployment. Do not create a disconnected demo or replace the existing public website.

Remove only the public-facing Admin entry point from the Finance App when the replacement CRM has passed the cutover gates in section 8. Preserve every other working Finance App customer feature and PWA behavior.

Product scope: Mutual Funds, Stocks & Financial Education, Insurance, and Loans. GST and Accounts & MIS remain out of scope. AMFI ARN 277739. The business is an AMFI mutual-fund distributor, not a SEBI Research Analyst; do not add stock calls, targets, stop-losses, or personalised stock recommendations.

## 2. Verified source inventory

Finance App repository: `ginniprasanthsuji-ops/FINEDUCATION-FINANCE-APP`, branch `main`.

Observed legacy customer features include:
- Income Tax, SIP, EMI/Loan, FD calculators and Monthly Budget Planner.
- NIFTY 50/SENSEX, Gold/Silver, Mandi rates, Weather, city fuel prices.
- Mutual Funds, Loans, Insurance, Credit Cards, Bonds placeholder.
- NTES/IRCTC links, About/Professional Profile, WhatsApp enquiry.
- PWA manifest, service worker and offline page.
- Partner referral links and click tracking.

This list is a source inventory, not a claim that every external data provider is currently healthy. Validate each customer feature before and after any related changes.

Legacy Admin capabilities observed:
- Admin sign-in and dashboard.
- Lead create/search/update/delete with product, reference and status.
- Commission records with due and received amounts.
- Referral click totals.
- Fuel price management.
- Admin bottom-navigation injection by the Finance App service worker.

Legacy backend observations:
- Firebase project configured in `.firebaserc`: `fineducation-finance-app-86376`.
- Finance App README documents Firebase Cloud Functions API in `asia-south1`.
- Firebase Functions includes a protected `POST /admin/fuel` route that verifies Firebase ID token and configured Admin UID before writing `fuelPrices`.
- Finance App frontend uses Firebase Auth and Firestore directly for legacy Admin leads, commissions and referral clicks.
- Checked-in Firestore rules deny client access to private collections; deployed rules and live operation still require verification.
- Cloudflare Worker source duplicates several API/admin routes, but `wrangler.toml` contains a D1 database ID placeholder and `api-config.js` contains a placeholder Worker hostname. Do not treat this Worker as a live source of truth without deployment evidence.
- Finance App service worker injects an Admin navigation entry. Removing only HTML markup would leave this second entry point.

Main repository: `ginniprasanthsuji-ops/FINEDUCATION-INSTITUTE-`, branch `main`. It has its own public website/PWA. Existing customer-facing sections and routes must be preserved. The existing customer sign-in/enquiry UI is not proof of a production customer-authentication backend.

Supabase project previously inspected: `jlxyprsbyoxxrzeemlag`. At the time of inspection, project status was ACTIVE_HEALTHY, public schema had zero tables, migration history had 19 entries, and four Edge Functions were active. Historical migration history includes a destructive legacy-feature removal. Several Edge Functions reference tables/functions that were absent at inspection. This Supabase project is NOT yet proven to be the production backend for the Main website or Finance App.

## 3. Target CRM modules

1. Dashboard: role-filtered KPIs for assigned leads, pipeline, commissions and recent activity.
2. Customers: customer profile, consent and contact preferences; avoid collecting unnecessary sensitive data.
3. Leads: product, reference, source, status, owner, timestamps, notes and assignment history.
4. Commissions: due, received, balance, payout/receipt references and immutable change history.
5. Referrals: product-wise referral click events and source analytics; do not invent missing historical data.
6. Fuel Admin: city-wise petrol/diesel prices, updater, update timestamp and audit trail, if this operation is still required by the business.
7. Staff/RM management: staff profiles, reporting relationships, assignment and active/inactive state.
8. Audit log: actor, action, entity, entity ID, timestamp and safe before/after metadata.
9. Settings: allowed product/status lists and operational configuration with strict role checks.

## 4. Proposed role model

- Super Admin: manage roles, staff, all records, settings and audit views.
- Admin: manage operational CRM records and staff assignments; cannot grant Super Admin.
- Manager / RM: view and update only assigned team/customer/lead records within their reporting scope.
- Staff: access only explicitly assigned records and permitted actions.
- Read-only / Auditor: view permitted records and audit history; no mutations.

All authorization must be enforced server-side and by database RLS. Hiding buttons or routes is not authorization. Role grants and sensitive changes must be audited. Avoid relying on a client-supplied role, user ID or owner ID.

## 5. Proposed data model (design only)

- `profiles`: auth user ID, display name, phone/contact, active state, created/updated timestamps.
- `staff_roles`: user ID, role enum, manager user ID, active state.
- `customers`: generated ID, display name, contact fields, consent metadata, created/updated timestamps.
- `leads`: generated ID, customer ID nullable until verified, product enum, reference, status enum, source, assigned user ID, created_by, timestamps.
- `lead_events`: lead ID, actor, event type, safe metadata, timestamp.
- `commissions`: generated ID, lead/customer reference, due amount, received amount, currency, status, recorded_by, timestamps.
- `commission_events`: commission ID, actor, event type, amount delta, reference, timestamp.
- `referral_clicks`: generated ID, product enum, source/campaign, occurred_at; aggregate historical counts only where original data can be exported and reconciled.
- `fuel_prices`: city key, petrol, diesel, updated_by, updated_at.
- `audit_logs`: actor, action, entity, entity ID, timestamp, safe metadata.

Use numeric/decimal types for money, non-negative constraints, foreign keys, indexes for owner/status/date filters, and server timestamps. Do not store Aadhaar, PAN, bank credentials, OTPs, passwords or full payment credentials in general CRM tables. Customer documents, if later required, need private object storage and short-lived signed access.

## 6. Data migration and source-of-truth policy

Before migration:
1. Confirm Firebase project identity and production usage with the owner/deployment configuration.
2. Export and checksum Firestore collections `adminLeads`, `adminCommissions`, `referralClicks`, and `fuelPrices`; retain a read-only backup.
3. Capture document IDs, timestamps, field names, record counts and export time. Do not assume undocumented fields.
4. Identify whether Cloudflare D1 has ever been provisioned or used; compare its data only if a real deployment/database is found.
5. Reconcile duplicates and conflicting records. Never silently overwrite; retain source IDs and migration provenance.
6. Import to staging first, compare counts and financial totals, then perform an approved production cutover with rollback plan.
7. Keep old records read-only until CRM verification is complete.

Do not migrate Firebase Auth identities by copying password hashes or credentials. Use a controlled account invitation/password-reset process and verify each role assignment.

## 7. Supabase readiness gate

Do not apply SQL to `jlxyprsbyoxxrzeemlag` until:
- The owner confirms this exact project is the intended CRM production/staging target.
- Its current schema, migrations, Edge Functions and storage are re-audited.
- A recoverable database backup/export is available.
- The destructive historical migration is understood and will not be replayed.
- A reviewed, additive migration and rollback/recovery plan are prepared.
- Staging verification passes.

Never disable RLS to make an operation work. Never expose service-role keys in browser code. Edge Functions must validate JWT/role and use approved CORS origins.

## 8. Cutover gates for removing the old Admin entry

Do not remove the legacy Admin UI until all gates pass:
- CRM login and server-side RBAC verified for every role.
- Lead create/read/update/search and assignment verified.
- Commission create/read/update and totals reconciled to source export.
- Referral metrics reconciled to source export (or explicitly marked unavailable).
- Fuel price update/read verified if retained.
- Audit logging verified for sensitive mutations.
- Finance App customer feature regression passes, including calculators, products, market/mandi/weather/fuel read views, partner links, WhatsApp, language UI, offline behavior and install/PWA navigation.
- Service worker no longer injects the old Admin button, while retaining customer bottom navigation, offline caching and existing non-admin behavior.
- Rollback path tested and deployment verified.

Only then remove the old Admin Login/dashboard entry and its Admin-only navigation/style/script code. Preserve backend records and any shared code still used by customer features. Do not delete Firebase project, Firestore collections, Functions or secrets as part of UI removal.

## 9. Implementation sequence

- Phase A — source/deployment verification and feature regression baseline.
- Phase B — CRM UI shell and authenticated route, without changing public pages.
- Phase C — additive schema, RLS policies, server-side authorization and audit log in confirmed staging.
- Phase D — CRM modules: customers, leads, staff/RM assignments, commissions, referrals, fuel.
- Phase E — export/import rehearsal, reconciliation and role-based QA.
- Phase F — production cutover and legacy Admin entry removal after section 8 gates.
- Phase G — post-deploy smoke tests, PWA/service-worker cache validation and rollback readiness.

## 10. Current execution status

Completed: repository/source inspection, legacy Admin feature inventory, preliminary backend mapping, and this implementation/migration plan.

Not completed: CRM UI/code, schema migration, live Firebase/Cloudflare deployment verification, data export/import, production cutover, old Admin removal, automated regression suite.

No production database writes or deployments have been performed as part of this plan.
