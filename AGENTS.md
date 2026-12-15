# FINEDUCATION INSTITUTE — Repository Rules

## Product
FINEDUCATION INSTITUTE public website, customer-facing PWA, staff portal and secure Admin CRM for permitted financial-services support.

## Source of truth
- Preserve the existing website and all working customer-facing options unless the active product specification explicitly removes a service or option.
- Remove only the public-facing Admin entry point. Keep secure Admin authentication, roles, backend permissions and CRM functionality.
- Do not create a disconnected demo or replacement website.
- Work on the existing `main` branch only. Do not create or switch to QA branches.
- Inspect dependencies before editing or deleting files, routes, data or integrations.
- Prefer small, reviewable changes and verify each change.

## Business and compliance
- Company: FINEDUCATION INSTITUTE.
- AMFI ARN: 277739.
- WhatsApp contact: 7794097864 (contact number only; not proof of Business API connectivity).
- No SEBI Research Analyst registration. Never publish stock buy/sell calls, price targets, stop-loss instructions or personalised stock recommendations.
- Stock content is educational only and must carry an appropriate disclaimer.
- Show mutual-fund risk and past-performance disclosures where applicable.
- Never fabricate returns, customer records, market data, payment confirmations or delivery metrics.
- Permitted product scope: Mutual Funds, Stocks & Financial Education, Insurance and Loans.
- Remove GST and Accounts & MIS modules from product UI/workflows as specified, after dependency review. Do not delete unrelated working customer options.

## Engineering and security
- Reuse the repository's existing stack and working components.
- Never hardcode credentials, OTPs, tokens or secrets.
- Never expose Supabase service-role keys in browser code.
- Enforce authentication and RBAC on the server and with RLS; never rely only on hidden UI.
- Keep customer documents private; use short-lived signed URLs.
- Do not disable RLS to bypass errors.
- Do not run destructive migrations or delete production data without verified target, impact review and recovery plan.
- Do not claim integrations, migrations, tests or deployments succeeded unless verified.

## UX
- Mobile-first, responsive and accessible.
- Support English, Telugu and Hindi.
- Use clear loading, empty, error and success states.
- Keep existing public routes and customer navigation stable wherever possible.

## Verification
- Run available lint, type-check, tests and production build after relevant changes.
- Record actual commands and outcomes.
- Document blockers and missing external credentials.
