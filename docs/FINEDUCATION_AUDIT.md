# FINEDUCATION INSTITUTE — Initial Repository Audit

**Audit date:** 2026-12-15  
**Repository:** https://github.com/ginniprasanthsuji-ops/FINEDUCATION-INSTITUTE-  
**Branch:** `main` (default branch verified)  
**Website:** https://fineducationinstitute.online/

## Executive summary

The repository currently appears to be a static HTML website rather than the Next.js/Supabase application described in the proposed target architecture. The root contains a large `index.html`, a separate `corporate-desk.html`, static JSON market data, and an `assets/` directory. No application source tree, package manifest, Supabase migration directory, or test configuration was visible in the inspected root listing.

The existing public website must be preserved and extended incrementally. No public Admin navigation entry was found in the inspected `index.html`; its Login / Sign Up modal explicitly describes itself as an enquiry form, not a real account login. Therefore, that customer enquiry flow must not be removed or misidentified as an Admin entry.

## Repository findings

### Repository and branch
- Repository: `ginniprasanthsuji-ops/FINEDUCATION-INSTITUTE-`
- Default branch: `main`
- Repository language reported by GitHub: HTML
- Root files inspected: `AGENTS.md`, `README.md`, `index.html`, `corporate-desk.html`, market JSON files and `assets/` listing.

### Existing project instructions
- Existing `AGENTS.md` described a different product named Stamped, with Next.js, merchant roles and loyalty stamp rules.
- Those instructions conflict with FINEDUCATION and must not guide this project.

### Public website
- `index.html` is approximately 88 KB and contains a single-page website with embedded CSS and JavaScript.
- Existing bottom navigation includes Home, Services, Calculators, Learn, Contact and Profile.
- Existing sections include Services, About, Daily Stock Recommendation, Market Updates, Useful Websites, Future Goals/calculators, Professional Profile and SIP Research.
- Existing customer Login / Sign Up modal sends an enquiry to WhatsApp. Its own UI says it is not a real account login.
- No string or link labelled Admin was found in the inspected `index.html`.
- Existing enquiry form and customer-facing navigation should be preserved.

### Existing service content requiring scope review
The current `index.html` includes enquiries for Mutual Funds, Insurance, Financial Education, Loans, ITR/Tax Support, GST Support, Accounts & Bookkeeping and Business Documentation.
The current `corporate-desk.html` includes Accounts & Bookkeeping, GST Support, MIS & Business Reports, Cash Flow Management, ITR & Tax Support and Business Documentation.
The target specification limits the product scope to Mutual Funds, Stocks & Financial Education, Insurance and Loans, and explicitly removes GST and Accounts & MIS. Review all routes, search text, forms, navigation, links and dependencies before removing or replacing out-of-scope modules. Do not accidentally remove unrelated customer options.

### Compliance issue identified
The current Daily Stock Recommendation area contains legacy wording referring to targets and stop-loss levels. This conflicts with the approved education-only stock policy because FINEDUCATION does not have SEBI Research Analyst registration. Replace prohibited recommendation language with factual educational company information and the required education-only disclaimer. Do not present personalised buy/sell calls, targets or stop-loss instructions.

### Data and integrations
- `market-research.json` and `market-updates.json` are present in the repository root.
- The inspected HTML contains a Supabase Storage image URL, but no Supabase application configuration was found in the inspected root files.
- The website's current enquiry form uses WhatsApp click-to-chat; this does not establish a WhatsApp Business API integration.
- The root listing did not show a package manifest, application source directory, migrations folder or automated test setup.

## Supabase environment inspection

A connected Supabase project named `finedu.inst@gmail.com's Project` was returned:
- Project reference: `jlxyprsbyoxxrzeemlag`
- Region: `ap-south-1`
- Status: `ACTIVE_HEALTHY`

The project reports a migration history containing earlier profile/auth/storage, fund-data, portfolio, NFO/IPO and RLS-related migration entries, followed by `remove_7_phase_fineducation_features_restore_legacy_app`.

However:
- The public-schema table listing returned no application tables.
- A read-only information_schema query showed platform schemas (auth, storage, realtime, etc.) but no application tables in public.
- Four active Edge Functions were listed: `sync-amfi-nav`, `delete-account`, `backfill-amfi-nav`, and `save-profile-identity`.
- Supabase security/performance/health checks returned no findings in the available check response.

**Important:** The project reference must be matched against the repository's intended environment before any DDL or data changes. Do not run migrations until this mapping and the unexpected absence of public application tables are resolved.

## Current feature status (evidence-based)

| Area | Initial finding |
|---|---|
| Public website | Existing static HTML website |
| Customer enquiry | WhatsApp enquiry form; not verified account authentication |
| Customer PWA | Not verified from inspected root files |
| Admin public option | No Admin entry found in inspected index.html |
| Secure Admin CRM | Not verified in repository |
| Staff portal | Not verified |
| Supabase app schema | No public application tables returned |
| Supabase Edge Functions | Four active functions listed |
| WhatsApp Business API | Not verified; click-to-chat only observed |
| Payments | Not verified |
| Automated tests/build | No package/test configuration visible in inspected root |
| Multilingual customer app | Existing corporate desk has Telugu content; full three-language app not verified |

## Safe implementation order

1. Correct repository-specific instructions and preserve the existing website.
2. Inventory all existing customer options and routes; establish regression checks.
3. Verify the intended Supabase project and reconcile migration history versus current schema.
4. Inspect all current UI strings and remove only explicitly out-of-scope services; retain permitted existing options.
5. Replace non-compliant stock recommendation wording with education-only content.
6. Design authentication, RBAC and customer CRM schema only after database/environment verification.
7. Implement customer and admin workflows incrementally, reusing the existing website.
8. Add integrations only with verified provider credentials and delivery callbacks.
9. Run available automated checks; introduce tests/build tooling only if compatible with the repository architecture.

## Limitations

This is an initial remote repository and connected-project audit. The GitHub connector provides file reads/writes but does not provide a local checkout, browser interaction, package installation or execution of the repository's test/build commands in this audit. No code test or production deployment is claimed.


## Implementation updates — 2026-12-15

The following changes were committed to `main` after the initial audit:

1. Replaced the stale Stamped-specific `AGENTS.md` with FINEDUCATION repository rules.
2. Updated the public `index.html` service catalogue:
   - Removed GST Support and Accounts & Bookkeeping service cards.
   - Updated service counts and search empty-state guidance.
   - Removed GST and Accounts & Bookkeeping from the customer enquiry interest selector.
   - Preserved the existing public navigation, customer enquiry modal and other service cards.
3. Replaced the Daily Stock Recommendation panel and image dependency with a Stock Market Learning educational checklist and an explicit no-SEBI-RA/no-investment-adviser disclosure.
4. Removed the obsolete JavaScript handler for the deleted daily stock image. This avoids null-element runtime errors after replacing the old image panel.
5. Updated `corporate-desk.html` to remove Accounts & Bookkeeping, GST Support and MIS & Business Reports cards and enquiry options. Cash Flow Management, ITR & Tax Support, Business Documentation and Financial Education remain.
6. Updated this README to reflect the current product scope and compliance disclosures.

### Post-change static checks
- Confirmed the original Home, Services, Calculators, Learn, Contact and Profile navigation targets remain in `index.html`.
- Confirmed no Admin link was added to public navigation; no Admin entry existed in the original inspected public page.
- Confirmed GST and Accounts service cards are absent from `index.html`.
- Confirmed GST, Accounts & Bookkeeping and MIS cards/options are absent from `corporate-desk.html`.
- Confirmed the old daily-stock image handler is removed and the educational replacement remains.
- Confirmed the customer WhatsApp enquiry form remains in place.

### Not yet verified
- No local browser rendering, accessibility audit, mobile-device test, automated test suite or production build was run; the connected GitHub capability used here supports repository file operations but not a local checkout/runtime.
- No live production website deployment was initiated or verified.
- No Supabase schema migration or database write was executed.
- Customer OTP authentication, staff portal and Admin CRM are not yet implemented/verified.
- The Supabase project-to-production mapping remains unconfirmed. Public schema returned no application tables despite migration history; resolve this before database implementation.
- WhatsApp Business API and payment gateway integrations remain unverified.

### Current implementation status
- Repository instructions and initial audit: COMPLETED AND VERIFIED (file commits and read-back verified).
- Removal of out-of-scope GST / Accounts / MIS UI options: IMPLEMENTED, STATIC CONTENT CHECKED; browser verification pending.
- Stock education compliance wording: IMPLEMENTED, STATIC CONTENT CHECKED; legal/compliance review pending.
- Existing public customer navigation and enquiry form preservation: STATIC CONTENT CHECKED; end-to-end browser verification pending.
- Secure Admin CRM and customer PWA: NOT IMPLEMENTED.
- Supabase customer application schema: BLOCKED pending environment/schema reconciliation.


## Critical Supabase recovery finding — 2026-12-15

A deeper read-only inspection of the connected project confirmed why the earlier schema check was empty.

### Confirmed database state
- Project reference: `jlxyprsbyoxxrzeemlag`; project status: `ACTIVE_HEALTHY`.
- `auth.users` currently contains 0 rows.
- `public` currently contains 0 base tables and 0 views.
- `public` contains 2 routines, but no application tables.
- There are 19 recorded Supabase migrations.
- The latest migration is `remove_7_phase_fineducation_features_restore_legacy_app` (version `20261214092354`).

### Root cause established from migration SQL

The latest migration explicitly dropped the earlier FINEDUCATION application schema, including:
- `public.profiles`
- `public.profile_identity`
- `public.schemes`
- `public.nav_history`
- `public.scheme_returns`
- `public.scheme_meta`
- `public.fund_watchlist`
- `public.portfolio_holdings`
- `public.nfo_updates`
- `public.ipo_updates`
- `public.featured_funds`

It also removed the auth profile trigger and related functions, including `public.is_current_user_admin()` and the private schema.

### Active-function mismatch
Four Edge Functions are still listed as active. In particular, the deployed `save-profile-identity` function writes to `public.profile_identity` and `public.profiles`, but both tables were dropped by the latest migration. This function cannot complete its profile-save workflow against the current schema. Do not expose the associated profile submission as a working feature until the schema is restored and the function is integration-tested.

The `delete-account` function still targets the private `avatars` bucket and Auth user deletion. The `sync-amfi-nav` function expects the missing schemes/NAV tables. Their current end-to-end health is not established.

### Storage state
- `avatars`: private bucket; JPEG only; 300 KB limit.
- `featured-posters`: public bucket; JPEG/PNG/WebP; 5 MB limit.
- Storage policies still include avatar owner policies and a public featured-poster read policy.

### Public website auth clarification
The public `index.html` Login / Sign Up modal is explicitly an enquiry-to-WhatsApp flow, not Supabase authentication. Do not represent it as a secure account login, and do not remove it as though it were a public Admin link. A real Customer OTP flow remains to be implemented.

### Recovery decision
Do not attempt to reverse the destructive migration by guessing or replaying old SQL. Do not apply a new schema migration yet. First create a versioned, forward-only recovery migration set based on the approved product specification, confirm the intended Supabase environment, restore only required application tables/functions, review grants and RLS, and test the existing Edge Functions against the restored schema. Preserve the current migration history; never delete migration records or disable RLS.

### Phase 1 status
- Supabase root cause: COMPLETED AND VERIFIED by read-only migration and catalog inspection.
- Application database recovery: NOT IMPLEMENTED; requires reviewed forward migrations.
- Customer OTP: NOT IMPLEMENTED.
- Admin role/RBAC: NOT IMPLEMENTED in current schema.
- AMFI NAV sync: function deployed, but backing tables are absent; NOT OPERATIONAL until restored and tested.
- No database writes or migrations were performed during this investigation.


## Follow-up frontend and PWA inventory — 2026-12-15

A recursive read-only inventory of the current `main` tree and a fresh static scan of `index.html` were completed.

### Repository inventory
- The recursive Git tree is complete (not truncated).
- Root contains `index.html`, `corporate-desk.html`, `README.md`, `AGENTS.md`, two market JSON files, two image assets, audit/recovery documentation and one recovery SQL migration.
- No `package.json`, lockfile, test configuration, build configuration, `manifest.json`, service-worker file, or separate application source directory is present in the current tree.

### PWA and frontend integration checks
- `index.html` contains four script tags, including inline scripts and the jsPDF CDN script.
- No web-app manifest link was found.
- No service-worker registration or service-worker reference was found.
- No `navigator.serviceWorker` or `manifest.json` reference was found.
- No Supabase client initialization or Auth API call was found in the public page. The only Supabase reference is a public image asset URL hosted under a different project reference; it is not evidence of an application backend connection.
- The page contains a form with id `authForm`, but its existing submit handler is the previously documented WhatsApp enquiry flow, not customer authentication.
- No Admin text was found in the current public `index.html` scan.

### Result and limitations
- Customer PWA installability and offline/background functionality are **not implemented or not evidenced in this repository** as of this scan.
- Customer OTP, Supabase browser integration, secure Admin CRM and staff portal remain unverified/not implemented.
- These are static repository checks only. No browser runtime, Lighthouse, accessibility, mobile-device, build or deployment test was run.
- No application source files or Supabase resources were changed by this follow-up inventory; only this audit document was updated. No Supabase database or Storage operation was performed.


## PWA foundation implementation — 2026-12-15

An additive PWA foundation was committed to `main`:
- Added `manifest.webmanifest` with app name, standalone display mode, theme/background colours and relative start/scope paths.
- Added `assets/fineducation-icon.svg` as the initial scalable app icon.
- Added `service-worker.js` with a narrowly scoped app-shell cache and network-first navigation fallback. It only handles same-origin GET requests; it does not intercept external services or submit/cache form data.
- Updated `index.html` to link the manifest/icon and register the service worker on secure contexts.

### Verification and remaining work
- GitHub read-back confirmed the manifest link and service-worker registration code are present.
- The latest PWA commit has no GitHub Actions push workflow run and no reported commit status checks.
- No live domain/browser test, Lighthouse PWA audit, Android install prompt test, iOS home-screen test, offline navigation test, or deployment confirmation has been performed.
- The icon is currently SVG only; add platform-tested PNG icons (including 192×192 and 512×512) and Apple touch icon before declaring broad install compatibility.
- Offline support is limited to the public app shell. Market data, external PDF library, WhatsApp enquiry delivery, corporate desk and any future authenticated workflows require separate online handling.
- This PWA foundation does not implement OTP, Supabase authentication, Admin CRM, staff portal, or backend data workflows.
- No Supabase database, Auth, Storage or Edge Function changes were made.


## Production domain deployment check — 2026-12-15

A live, uncached fetch was performed against the custom domain after the PWA commits:
- `https://fineducation.space/` returned HTTP **200** and served the public static FINEDUCATION homepage.
- `https://fineducation.space/manifest.webmanifest` returned HTTP **404**.
- `https://fineducation.space/service-worker.js` returned HTTP **404**.

### Deployment conclusion
The public homepage is reachable, but the new PWA assets committed to `main` are not present on the production domain. Therefore the latest PWA commit is **not deployed/served by the custom domain**. This is direct production-fetch evidence, not an assumption based on GitHub status.

The GitHub repository connection available for this audit did not expose the Pages configuration endpoint or a Pages deployment action. No deployment workflow was triggered and no hosting/DNS settings were changed. Next deployment step requires confirming the repository's configured Pages source (branch/folder or GitHub Actions) and its deployment permissions, then publishing from the intended source and rechecking the custom domain. Do not claim PWA deployment until the two asset URLs return HTTP 200 and the service worker is registered in a real browser.


## Follow-up live PWA asset verification — 2026-12-15

A fresh uncached production fetch was performed after the earlier 404 check:
- `https://fineducation.space/manifest.webmanifest` returned HTTP **200** with content type `application/manifest+json`.
- `https://fineducation.space/service-worker.js` returned HTTP **200** with content type `application/javascript`.
- `https://fineducation.space/` returned HTTP **200`; the live page metadata identifies the FINEDUCATION title and SVG favicon.
- GitHub read-back of `main/index.html` confirms the manifest link and secure-context service-worker registration code remain present.

### Updated deployment conclusion
The two previously missing PWA assets are now being served by the production custom domain. This supersedes the earlier 404 deployment observation. The asset availability is verified, but a real browser registration/installability check, Lighthouse audit, Android/iOS installation test, and offline navigation test remain outstanding. The manifest currently declares the SVG icon only; PNG 192×192, PNG 512×512 and an Apple touch icon are still recommended for broad platform compatibility.

No repository code, hosting configuration, Supabase database, Auth, Storage or Edge Function was changed during this verification. This section records live read-only checks only.


## Browser runtime and offline PWA verification — 2026-12-15

A live isolated-browser test was completed against https://fineducation.space/ without submitting forms, signing in, or changing server-side user data.

### Runtime results
- Homepage loaded successfully; document title: `FINEDUCATION INSTITUTE | Financial & Business Services`.
- The page's manifest link resolved successfully (HTTP 200); parsed app name is `FINEDUCATION INSTITUTE` and display mode is `standalone`.
- Service Worker API is supported in the test browser.
- A registration exists for scope `https://fineducation.space/`.
- Active worker script: `https://fineducation.space/service-worker.js`; state: `activated`.
- `navigator.serviceWorker.ready` resolved successfully.

### Offline app-shell test
- Cache Storage contains `fineducation-shell-v1`.
- Cached same-origin app-shell entries: `/`, `/index.html`, `/manifest.webmanifest`, and `/assets/fineducation-icon.svg`.
- With offline mode emulated in the isolated test browser, the homepage rendered from the service-worker cache and the main heading “Your Financial Journey, Simplified.” was present.
- Online mode was restored after the test.

### Scope and limitations
- This confirms service-worker registration and basic offline homepage app-shell rendering in one isolated desktop browser session.
- It does not establish Android install prompt behavior, iOS Add to Home Screen behavior, Lighthouse/PWA score, cross-browser compatibility, offline availability of market JSON/external PDF/WhatsApp, or authenticated application workflows.
- The manifest still declares only the SVG icon. Platform-tested PNG 192×192, PNG 512×512 and Apple touch icon remain outstanding.
- No production data, Supabase resources, hosting configuration, or user records were changed by this browser test.
- The earlier statement that browser registration/offline testing was outstanding is superseded for this limited desktop-browser scope; mobile installation and broader compatibility testing remain pending.


## Mobile viewport and backend mapping recheck — 2026-12-15

### Mobile viewport browser check
- Opened the live public site in an isolated browser and explicitly resized the viewport to 390×844 CSS pixels.
- The page reported document width 375 CSS pixels and no horizontal overflow at that viewport.
- Manifest URL resolved to the production domain; Service Worker API was available.
- The manifest currently contains only the SVG icon. No apple-touch-icon link is present in the page, so iOS home-screen icon compatibility is incomplete.
- This is a responsive viewport check, not a real Android Chrome install or iOS Safari Add to Home Screen test. The browser environment does not prove native device install behaviour.

### Supabase mapping and backup recheck
- Read-only project check: jlxyprsbyoxxrzeemlag, ACTIVE_HEALTHY, PostgreSQL 17, region ap-south-1.
- Current public and private application table listing is empty.
- Migration ledger still contains 19 entries, including the final destructive remove_7_phase_fineducation_features_restore_legacy_app migration.
- Current repository index.html does not initialize a Supabase client or call Supabase Auth; the visible Login/Sign Up UI remains a WhatsApp enquiry flow. The checked-in site therefore does not establish that this connected project is the production website backend.
- The available Supabase tool operations do not expose a database-backup inventory/export verification operation. Database backup timestamp and Storage object backup remain unverified. No backup restore was attempted.
- No SQL, Auth, Storage, secrets, or Edge Function changes were made.

### OTP, Admin CRM, Staff Portal and integration status
- No customer OTP authentication has been deployed. APITxT credentials are not available in the project secret store through the inspected operations; do not test/send paid SMS until the account API key is configured securely and provider request/template requirements are confirmed.
- No Admin CRM or Staff Portal exists in the inspected public frontend source.
- With application tables absent, application RLS policy testing cannot be meaningfully completed; only platform Storage policies remain from the prior catalog review.
- Four existing Edge Functions remain deployed, but the prior source audit shows dependencies on missing application tables/RPCs for profile identity and AMFI workflows. No live function invocation or redeployment was performed in this recheck.

### Next safe gates
1. Confirm the public site’s intended Supabase project mapping through the website’s hosting/configuration owner; the repository source currently contains no Supabase project URL.
2. Verify a restorable database backup in Supabase Dashboard and separately preserve Storage object bytes.
3. Review and approve a forward-only schema recovery migration; do not replay the destructive final migration.
4. Configure APITxT credentials only as server-side Supabase secrets, then implement and test the Supabase Send SMS Hook/OTP flow.
5. Build Admin and Staff portals only after restoring and verifying profiles, role assignment, audit logging, and RLS policies.
6. Complete real-device Android Chrome and iOS Safari installation tests. Add and publish PNG 192×192, PNG 512×512, and Apple touch icon assets before claiming full PWA install compatibility.

This recheck is read-only apart from this documentation commit. No production data or Supabase configuration was changed.

## 2026-12-15 — Razorpay payment entry point
- Added a dedicated Payments section to `index.html` on the Main branch.
- Added a Pay navigation tab that anchors to the new section.
- Payment destination is the user-provided Razorpay page: https://razorpay.me/@fineduactioninstitute
- Copy explains that customers should confirm service scope and fees before paying, verify merchant/service/amount on Razorpay, and retain the transaction receipt.
- Added a clear distinction: this link collects FINEDUCATION service fees; it is not a government Income Tax or GST payment portal. Statutory taxes must be paid through the relevant official government portal.
- Added WhatsApp contact for fee confirmation.
- Commit: `1feeac19fd4770bf36dd2c96a44ab1b7cb0dd64d`.
- Live production verification (fresh page fetch): `#payments` section present, Pay tab present, exact Razorpay URL present, and government-payment disclaimer present.
- This change does not implement payment verification, webhook reconciliation, invoices, refunds, or automatic service activation. No Razorpay API credentials or secrets were added, and no payment was initiated.


## Official domain lock — 2026-12-15

The sole approved production domain for all FINEDUCATION INSTITUTE work is `https://fineducationinstitute.online/`. This supersedes historical references in earlier audit entries to `fineducation.space`. Do not configure, publish, test, or link new FINEDUCATION work to any other domain. The repository custom-domain file (`CNAME`) must match `fineducationinstitute.online`. Payment page, thank-you page, Razorpay callback URLs, PWA manifest/service worker scope, canonical metadata and all customer/admin routes must use this same domain. A domain-file change alone does not prove DNS, hosting, SSL or production deployment; verify each independently before claiming the domain is live.


## Official .online live deployment recheck — 2026-12-15

Fresh uncached public fetches were performed against the sole approved domain, `fineducationinstitute.online`:
- `https://fineducationinstitute.online/` returned HTTP **200**, but the served page title/content identify it as **FINEDUCATION FINANCE APP**, not the FINEDUCATION INSTITUTE homepage represented by the current `main/index.html`. This is a production/source mismatch; do not assume the latest Main homepage is deployed.
- `https://fineducationinstitute.online/service-worker.js` returned HTTP **200** and JavaScript content.
- `https://fineducationinstitute.online/thank-you.html` returned HTTP **404** (GitHub Pages “File not found”).
- `https://fineducationinstitute.online/manifest.webmanifest` returned HTTP **404** (GitHub Pages “File not found”).

### Deployment conclusion and next action
The custom domain is resolving to a GitHub Pages response, but the currently served content is not aligned with the latest Main branch website files. The service-worker URL exists, but the manifest and Thank You page do not. Therefore the production deployment is **not complete** and PWA/payment redirect readiness must not be claimed.

The repository connector still does not expose the GitHub Pages configuration/deployment settings endpoint. Do not change DNS records or publish another domain. Next, inspect the repository's Pages source and deployment workflow/permissions in GitHub Settings, ensure the intended source is `main` with the correct root output, trigger a deployment only after that configuration is confirmed, then re-fetch the four exact `.online` URLs. Keep all work on `main` and the sole approved domain `fineducationinstitute.online`.

This check was read-only against production. No DNS, hosting, Razorpay, Supabase, or user data settings were changed.


## Main-branch publish-source investigation — 2026-12-15

Read-only repository checks confirm:
- `main/manifest.webmanifest` exists at repository root (blob SHA `5b9c82db35f9b19c2ac96be50ac17ec0d3f8882d`).
- `main/thank-you.html` exists at repository root (blob SHA `acd4e586d88bfcdc07f642a043e11b05ec0da0e0`).
- `main/CNAME` contains exactly `fineducationinstitute.online` (blob SHA `ea21582c3eed13dc7e495f2701493024b350fd8b`).
- Probes for common workflow paths `.github/workflows/pages.yml`, `deploy.yml`, `static.yml`, and `main.yml` returned not found.
- GitHub Actions workflow-run lookup for audit commit `8bf539b4ca6cb45c87047fa4fc9a20c9337065ab` with event `push` returned no runs.

This narrows the mismatch: the required root files exist in Main but are not served by the live custom domain. The available GitHub connector does not expose repository Pages settings or the workflow listing/configuration endpoint, so the configured publish source cannot be determined from this session. Do not create a guessed workflow or alter DNS/hosting. Inspect Settings → Pages in the repository, confirm the actual source (branch/folder or GitHub Actions), then deploy the intended Main root and re-test the official .online URLs.


## Second repository with conflicting custom-domain declaration — 2026-12-15

A further read-only inventory of repositories accessible to the linked GitHub account found a second public repository, `ginniprasanthsuji-ops/FINEDUCATION-FINANCE-APP`, alongside the intended `ginniprasanthsuji-ops/FINEDUCATION-INSTITUTE-` repository.

The second repository's `main/CNAME` also contains exactly `fineducationinstitute.online`. Its `main/index.html` page title and description are `FINEDUCATION FINANCE APP` / `Explore financial products and partner services with FINEDUCATION FINANCE.`, matching the title and description returned by the live official domain homepage. Its service worker also uses the cache name `fineducation-v27`, matching the live service-worker response. The second repository does not contain a root `manifest.webmanifest` or `thank-you.html` at the checked paths.

### Significance
This is strong evidence that the custom domain's currently served homepage and service worker correspond to the separate FINEDUCATION-FINANCE-APP repository, not the intended FINEDUCATION-INSTITUTE- repository's latest Main files. Both repositories declaring the same custom domain is a configuration conflict that must be resolved at the GitHub Pages ownership/source level. The connector does not expose the Pages settings endpoint, so the actual active Pages configuration still cannot be asserted from this session alone.

### Safety decision
- Do not delete, rename, or edit the second repository's CNAME or files without an explicit scope decision and verified Pages settings; it may be the currently active site.
- Do not create a third Pages workflow or change DNS as a workaround.
- In GitHub, inspect Settings → Pages for both repositories. Confirm which repository currently owns the custom domain and which source is published. The intended destination is the FINEDUCATION-INSTITUTE- repository, branch `main`, root output, on the sole approved domain `fineducationinstitute.online`.
- Only after confirming the active Pages owner/source should the domain be detached from the unintended repository and attached to the intended repository using GitHub's supported Pages settings, then deploy and recheck the homepage, manifest, service worker and thank-you page.

This investigation was read-only. No repository other than this audit document was changed; no Pages settings, DNS, hosting, Supabase, Razorpay or production data were modified.


## Customer Help Desk frontend implementation — 2026-12-16

An additive customer enquiry section was committed to `main` in `index.html` (commit `72106ae4b5df74f9e15e04e677e9fe9eba105ee0`).

### Implemented in the public page
- Added a mobile-responsive Customer Help Desk section with complaint, service request and order-status enquiry categories.
- Added a customer enquiry form with name, mobile number, request type and a short description.
- Added request types for ITR support and SIP new registration, start, pause, date change, top-up and doubts/enquiries.
- Form validation prepares a WhatsApp message to the existing published contact number. The customer must review and press Send in WhatsApp.
- Preserved the existing homepage, services, SIP Calculator/Research, manifest link and service-worker registration.
- Did not add a public Admin entry point.

### Explicit limitations and safety
- This is an enquiry hand-off only. It does not save a request in a database, provide authenticated customer order history, or confirm that a service/SIP instruction has been completed.
- KYC upload is intentionally not enabled. Customer OTP, private storage, access policies/RLS and server-side upload validation must be restored and tested first. Automatic 1 MB compression is not yet implemented.
- The form warns customers not to submit PAN, Aadhaar, bank details, OTPs or passwords in the WhatsApp enquiry.
- No Supabase database, Auth, Storage, Edge Function, DNS or hosting configuration was changed.

### Static read-back verification
- GitHub read-back of `main/index.html` confirms the Customer Help Desk, complaint and order enquiry choices, ITR request, all six SIP request types, WhatsApp submit handler, KYC safety notice, existing SIP Research section, PWA manifest and service-worker registration.
- These are source-level checks only. No live browser/mobile test, end-to-end WhatsApp delivery test, or automated build/test suite was run after this commit.

### Backend gate remains unresolved
- The connected Supabase project reference `jlxyprsbyoxxrzeemlag` was previously discovered, but the user has not explicitly confirmed that this is the intended production backend.
- The last verified database inspection found no public application tables and zero Auth users, despite migration history and deployed Edge Functions.
- No migration was applied. Before implementing real Customer OTP, request persistence, KYC upload or Admin CRM, verify the target project and prepare a reviewed forward-only recovery migration set with RLS and grants.


## Customer request form enhancement — 2026-12-16

The Customer Help Desk on `main` now renders request-specific fields for:
- New SIP registration: fund / AMC, monthly amount, preferred SIP date and investment horizon.
- SIP start: fund, optional last four Folio digits, requested start month and current SIP amount.
- SIP pause: fund, optional last four Folio digits, requested pause month and reason.
- SIP date change: fund, optional last four Folio digits, current and requested dates, effective month.
- SIP top-up: fund, optional last four Folio digits, current and requested SIP amounts, effective month.
- ITR support: assessment year and income source.

Submitted dynamic fields are appended to the WhatsApp draft. The customer must still review and press Send. No customer record is persisted and no request status or service completion is created by this handoff.

### Safety and verification
- The form explicitly avoids collecting full Folio, PAN, Aadhaar, bank account or OTP details.
- KYC uploads remain disabled pending verified authentication, private storage and RLS.
- Static GitHub read-back checks confirmed each request-specific form, dynamic detail inclusion, WhatsApp handoff, KYC warning, SIP Research section and service-worker registration are present.
- No SQL migration was applied; the restored-schema SQL file remains review-only.
- No browser execution, live WhatsApp send, customer authentication test or production deployment is claimed.


## Backend re-check — 2026-12-16

A fresh read-only check of the connected Supabase account returned one project:
- Project: `finedu.inst@gmail.com's Project`
- Ref: `jlxyprsbyoxxrzeemlag`
- Region: `ap-south-1`
- Status: `ACTIVE_HEALTHY`

Current live state:
- `public` schema: 0 tables returned.
- Migration ledger: 19 entries; latest is `20261214092354 remove_7_phase_fineducation_features_restore_legacy_app`.
- Active Edge Functions: `backfill-amfi-nav`, `save-profile-identity`, `sync-amfi-nav`, `delete-account`.
- The repository's `20261215000000_restore_fineducation_schema.sql` is a review-only recovery script; it is not in the live migration ledger and has not been applied.

**Backend implementation gate remains open:** the project is visible and healthy, but the empty application schema conflicts with the existing migration history and deployed functions. The user's intended production backend still needs explicit confirmation before any schema restoration or CRM migration. No database DDL, Auth, Storage, Edge Function or production configuration was changed during this re-check.


## GitHub Pages deployment verification — 2026-12-16

The GitHub Actions run for commit `216bb089b9036fce45117b05a1db2b1eaf7d8f45` completed successfully:
- Build job: success (Jekyll build and artifact upload).
- Report-build-status job: success.
- Deploy job: success (`Deploy to GitHub Pages` step completed).
- Workflow run: `49732859146`.

This confirms GitHub Pages accepted and deployed the repository revision. It does not independently verify that every custom domain/edge cache is serving the newest HTML, nor does it replace mobile browser testing of the new forms. The earlier overlapping Pages run for the immediately preceding audit-only commit was cancelled; the final run for the latest Main commit succeeded.


## 2026-12-16 — Customer Help Desk validation refinement
- Tightened client-side required-field validation for SIP Start, SIP Pause, SIP Date Change, SIP Top-up, and ITR enquiry details.
- Kept fund/AMC name and Folio last-four digits optional; no full Folio, PAN, Aadhaar, bank account, OTP, or password fields were added.
- This remains a WhatsApp enquiry handoff only. It does not execute SIP instructions, submit tax returns, persist records, or create admin CRM entries.
- No database, authentication, storage, Edge Function, or SQL migration changes were made.


## 2026-12-16 — Indian mobile validation refinement
- Customer Help Desk now accepts a valid Indian 10-digit mobile number, optionally prefixed with +91 or 91; spaces, hyphens and parentheses are normalized before validation.
- The WhatsApp enquiry draft uses the normalized 10-digit number.
- Browser-native pattern validation and submit-handler validation both enforce the rule.
- No database, Auth, Storage, Edge Function or SQL changes were made.


## 2026-12-16 — Customer mobile input pattern alignment
- Corrected the Customer Help Desk mobile input's native HTML pattern so it accepts the same optional spaces, hyphens and parentheses that the submit handler already normalizes.
- Increased the input length limit to accommodate formatted Indian numbers with an optional +91 prefix.
- The normalized value is still validated as a 10-digit Indian mobile number beginning 6–9 before the WhatsApp enquiry is prepared.
- This is client-side validation only; it does not add request persistence, authentication, CRM, or backend verification.
- No Supabase, SQL, Auth, Storage, Edge Function, or production configuration was changed.


## 2026-12-16 — Customer Help Desk ↔ CRM backend contract alignment

- Read the current Main-branch `index.html` Help Desk fields and compared them with the review-only Edge Function and SQL category/form-field allow-lists.
- Added the exact ten UI-label-to-API-category mappings and the six dynamic field-name groups to `docs/CUSTOMER_ADMIN_CRM_API_CONTRACT.md`.
- Confirmed all dynamic field names used by the six current SIP/ITR forms appear in both the Edge Function draft and SQL allow-list. This is a static source comparison, not an end-to-end request test.
- Fixed the SQL draft's JSON scalar extraction to use `item.value #>> '{}'`, rather than trimming quote characters from the serialized JSON text.
- Added a separate database trigger in the review-only SQL draft for mandatory SIP/ITR fields, SIP amount bounds, month formats, and SIP day bounds. This is important because authenticated users can call the public create RPC directly and must not bypass validation performed by an Edge Function.
- Updated the RLS test plan to include direct-RPC validation-bypass tests.
- No customer browser adapter was added. The Help Desk still sends a WhatsApp draft; it does not call the Edge Function or save requests to Supabase.
- No SQL was executed, no Supabase function was deployed, and no Auth, Storage, secrets, or production settings were changed.
- PostgreSQL syntax/runtime tests and all RLS/concurrency tests remain NOT executed. The SQL and TypeScript files remain review-only drafts.
- Production project identity and separate database + Storage backup confirmations remain outstanding gates.


## 2026-12-16 — Customer browser OTP/request adapter draft

- Added `docs/code-drafts/customer-portal-client.ts` on Main as a review-only browser integration draft.
- Uses current Supabase JS Auth patterns for SMS OTP request and verification, then confirms the signed-in user with `auth.getUser()`.
- Adds Indian mobile normalization, maps all ten existing Help Desk labels to canonical CRM categories, and allow-lists the current six SIP/ITR dynamic form groups.
- Adds a customer create-request call to the proposed `customer-requests` Edge Function with a caller-retained UUID idempotency key for safe retries.
- The payload intentionally does not trust or transmit client-supplied user IDs, phone numbers, or display names as identity. Ownership is expected to come from the verified Auth JWT.
- No publishable key, service-role key, project URL, or SMS provider secret was added to the source.
- This file is not imported by `index.html`; the live Help Desk remains WhatsApp-only. The draft is not compiled, browser-tested, or connected to a Supabase project.
- No Auth settings, SQL, Storage, Edge Functions, secrets, or production configuration were changed.
