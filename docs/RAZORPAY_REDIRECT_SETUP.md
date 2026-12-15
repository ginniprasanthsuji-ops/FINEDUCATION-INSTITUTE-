# FINEDUCATION INSTITUTE — Razorpay Thank-you Redirect Setup

Date: 2026-12-15
Branch: main

## Current website implementation
- Customer payment entry point: `https://razorpay.me/@fineduactioninstitute`
- Thank-you page: `https://fineducationinstitute.online/thank-you.html`
- Thank-you page source is committed in the repository root as `thank-you.html`.

## Important distinction
The static Razorpay profile/payment URL currently linked from the website is not proof that a redirect has been configured. The website repository cannot change merchant-dashboard settings. No Razorpay Dashboard setting was changed or verified as part of this work.

Razorpay Payment Links support a `callback_url` and require `callback_method=get` when that URL is supplied. For individually generated links, use:
- `callback_url=https://fineducationinstitute.online/thank-you.html`
- `callback_method=get`

See Razorpay Payment Links API documentation: https://razorpay.com/docs/api/payments/payment-links/

## Recommended merchant setup and test
1. Sign in to the FINEDUCATION INSTITUTE Razorpay Dashboard using the merchant account owner credentials. Do not share passwords, OTPs, API secrets, or secret keys in chat or source control.
2. Check whether the current `razorpay.me/@fineduactioninstitute` profile link exposes a success-redirect setting in the Dashboard. If no such setting is available for this link type, do not assume that editing the website URL will enable a redirect.
3. Prefer creating an individual Payment Link for each confirmed customer fee, with the callback URL and method above, where the Dashboard/API flow supports them.
4. If API-created links are used, create them server-side only. Keep Razorpay key secret and webhook secret in server-side environment secrets; never place them in browser JavaScript.
5. Configure a Razorpay webhook (for example, the relevant payment-link paid / payment captured events supported by the account) and verify the webhook signature server-side. Treat browser redirect query parameters as untrusted; never mark an invoice paid based only on arriving at the thank-you page.
6. Test a successful payment, a failed/cancelled payment, a duplicate webhook delivery, and a delayed webhook. Confirm the page copy never claims verified success unless the backend has independently confirmed the captured payment.
7. Verify the live URL after the hosting deployment: `https://fineducationinstitute.online/thank-you.html`.

## Current status
- Thank-you page HTML: committed to Main.
- Website hosting deployment: not verified from this task.
- Razorpay merchant Dashboard redirect: not configured or verified from this task.
- Server-side payment verification/webhook flow: not implemented by the static thank-you page.
- No payment credentials or secrets were accessed or changed.
