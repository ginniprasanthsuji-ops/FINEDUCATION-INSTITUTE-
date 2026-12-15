# FINEDUCATION CRM — Authentication and First Admin Provisioning

Status: implementation design only. No Auth settings, users, database roles, or secrets have been changed.

## 1. Current verified application state

- Main repository is a static HTML/PWA site with no checked-in Supabase client initialization or Supabase Auth calls in the inspected public pages.
- The public Login / Sign Up modal is a WhatsApp enquiry form, not an authenticated session.
- The connected Supabase project ref is `jlxyprsbyoxxrzeemlag`, but the public website source does not reference it. Production website-to-project mapping is therefore not proven.
- The inspected Supabase project had zero Auth users and zero application tables in `public` at the time of the read-only audit.
- The old Finance App is a separate Firebase-backed source/reference project. Do not silently transplant its Admin UID or Firebase permissions into this Main repo.

## 2. Authentication architecture

Preferred direction, subject to project-owner confirmation:
- Supabase Auth for staff sign-in and session lifecycle.
- CRM application served as a same-origin protected route within the existing Main repository/deployment.
- Browser client may contain only the project URL and publishable/anon key. Never include service-role or secret keys.
- Every CRM data operation must be protected by database RLS and, where privileged operations are needed, a trusted server-side Edge Function.
- UI route guards are for navigation only; they are not authorization.
- Staff access is granted only when an active row exists in `crm_staff`. A normal Auth account without that row must see an access-denied state.
- Never accept role, staff status, assignment scope, or Admin status from user-editable metadata or form fields.

## 3. First Super Admin bootstrap

Do not implement public Admin signup.

Provision the first Super Admin only after:
1. The project owner confirms the exact Supabase project and intended production environment.
2. A restorable database backup and separate Storage object backup are verified.
3. The owner creates/authenticates the intended staff account through the approved Auth method.
4. The account UUID is independently read from the trusted Supabase Auth dashboard/API, not copied from browser input.
5. An owner-controlled administrative operation inserts the exact UUID into `crm_staff` with role `super_admin`, active status, and an audit record.
6. A read-only verification confirms the account can enter CRM and an ordinary account cannot.

The initial provisioning operation must not be callable by anon users, ordinary authenticated users, or by a client-supplied role parameter. Do not create a general-purpose role escalation RPC.

## 4. Role model and access expectations

| Role | Intended scope |
|---|---|
| Super Admin | All CRM modules, staff provisioning, policy and configuration administration |
| Admin | All operational CRM records; no ability to create another Super Admin |
| Manager | Own team and direct-report operational records |
| RM | Assigned customers, leads and related permitted records |
| Staff | Records they created or are assigned |
| Auditor | Read-only access to explicitly approved audit and operational views |

These are proposed product roles. Exact module-level permissions and multi-level reporting hierarchy require tests before enabling.

## 5. Session and account controls

- Require verified identity according to the chosen Auth method; do not assume OTP is already configured.
- Implement sign-in, sign-out, session refresh, expired-session handling and access-denied states.
- Re-check active staff membership on protected data requests; do not rely on stale browser state.
- Role changes and staff deactivation must be owner/Admin-controlled and audit logged.
- Do not expose sensitive identity documents or PAN data in CRM list views.
- Add rate limits and safe retry/idempotency for privileged server operations.
- CORS must allow only confirmed production origins; CORS is not an authorization mechanism.

## 6. Frontend route and public navigation

- CRM entry route should not appear in public customer navigation.
- A direct CRM URL may exist, but every route and data request must require a valid staff session and active staff membership.
- Preserve the existing public website, customer PWA navigation, calculators, market education content, profile, payment links and WhatsApp contact.
- Do not remove the old Admin interface from the separate Finance App reference repository.
- Do not remove any old Admin-dependent source workflow until its replacement is implemented and verified in this same Main project.

## 7. Required verification matrix

| Test | Expected result |
|---|---|
| Anonymous user opens CRM | Sign-in required; no CRM data returned |
| Authenticated customer without staff row | Access denied; no CRM data returned |
| Active RM requests own assigned lead | Allowed |
| RM requests another team's unassigned lead | Denied |
| Staff attempts to change own role | Denied |
| Admin attempts to create Super Admin | Denied unless separate owner-controlled process |
| Deactivated staff reuses an old session | CRM data access denied |
| Expired/invalid token | Request rejected |
| Anon requests CRM tables directly | Denied |
| Browser bundle inspected for service-role key | No secret present |
| Audit log read by RM | Denied unless explicitly granted |
| Public customer navigation inspected | No Admin/CRM entry point |

## 8. Blocking gates before implementation/deployment

- [ ] Confirm the exact Supabase project is the intended CRM backend and production environment.
- [ ] Verify database backup/restore and separate Storage object backup.
- [ ] Decide and configure the approved staff authentication method.
- [ ] Review the CRM schema draft against current Supabase docs and staging behavior.
- [ ] Test RLS policies in a disposable staging project with multiple roles.
- [ ] Implement trusted audit writes and privileged server functions.
- [ ] Add browser client using pinned dependency versions and a committed lockfile if a package/build system is adopted.
- [ ] Run security, functional, accessibility, and mobile regression tests.
- [ ] Only after CRM parity is verified, remove the obsolete public Admin entry point from the relevant deployed app.

## 9. Explicit non-actions

This design document does not:
- Create an Auth user or Super Admin.
- Change Auth providers, OTP settings, secrets, CORS or project configuration.
- Apply SQL or modify Edge Functions.
- Add a fake login screen or demo records.
- Remove old Admin UI or existing customer-facing features.
- Claim CRM is deployed or operational.
