# Stamped – project rules
Product: multi-merchant digital loyalty stamp-card platform for small Indian businesses.
Stack: Next.js App Router + TypeScript strict, Tailwind, mobile-first PWA, Supabase (Postgres, phone OTP auth, RLS on every table), Zod validation, Vitest + Playwright.
Timezone: Asia/Kolkata. i18n: English + Telugu from day one (no hardcoded UI strings).
Roles: customer, merchant_owner, merchant_staff, admin. Enforce on server + RLS, never only UI.
Stamp rules:
1. Merchant shows dynamic QR: HMAC-signed, single-use, expires in 60s.
2. Scan is verified (signature, expiry, unused) and token marked used in ONE DB transaction.
3. max_stamps_per_day per customer per program (Asia/Kolkata day).
4. current_count always equals SUM(stamp_ledger.delta); never change count without a ledger row.
5. Idempotency key on every stamp request.
6. Reaching stamps_required → card "reward_ready"; redemption needs staff confirmation; then reset via ledger row and new cycle.
7. Every stamp, redemption, manual adjustment writes audit_logs.
8. Stamps have no cash value. No wallets, balances or money storage.
Working rules: small commits per step; run tests after each step and report results; no secrets in code (use .env.example); do not build features outside the current prompt.