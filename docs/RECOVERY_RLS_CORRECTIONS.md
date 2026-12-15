# FINEDUCATION INSTITUTE — Recovery RLS Corrections

Status: review guidance only. This document does not apply SQL or change Supabase.

## 1. Split public reads from Admin reads

The recovery migration currently defines these policies with a combined role target:

- `Read published NFOs or admin` on `public.nfo_updates`
- `Read published IPOs or admin` on `public.ipo_updates`
- `Read published featured funds or admin` on `public.featured_funds`

Each policy targets `anon, authenticated` and calls `public.is_current_user_admin()` in its predicate. But the migration revokes EXECUTE on that function from `anon` and grants it only to `authenticated` and `service_role`. Do not grant Admin-check execution to `anon`.

Replace each combined policy with two SELECT policies:

```sql
-- NFO
drop policy if exists "Read published NFOs or admin" on public.nfo_updates;
create policy "Public read published NFOs"
  on public.nfo_updates for select to anon, authenticated
  using (is_published);
create policy "Admin read all NFOs"
  on public.nfo_updates for select to authenticated
  using ((select public.is_current_user_admin()));

-- IPO
drop policy if exists "Read published IPOs or admin" on public.ipo_updates;
create policy "Public read published IPOs"
  on public.ipo_updates for select to anon, authenticated
  using (is_published);
create policy "Admin read all IPOs"
  on public.ipo_updates for select to authenticated
  using ((select public.is_current_user_admin()));

-- Featured funds
drop policy if exists "Read published featured funds or admin" on public.featured_funds;
create policy "Public read published featured funds"
  on public.featured_funds for select to anon, authenticated
  using (is_published);
create policy "Admin read all featured funds"
  on public.featured_funds for select to authenticated
  using ((select public.is_current_user_admin()));
```

Keep the existing authenticated-only Admin INSERT, UPDATE and DELETE policies. PostgreSQL permissive policies are OR-combined, so authenticated Admins can read all rows while ordinary authenticated users and anonymous visitors can read only published rows.

## 2. Admin bootstrap must be owner-controlled

- Signup trigger must always insert role `user`; never accept role from user metadata.
- Authenticated users must not receive UPDATE privilege on `profiles.role`.
- Do not add a public Admin signup, role-change RPC, or client-side Admin flag.
- Create the first Admin only after the intended owner account has authenticated and its UUID has been independently verified. Use the trusted Supabase SQL Editor / owner-controlled administrative process, not a browser client or user-supplied metadata.
- Record who authorized the bootstrap and verify the resulting role through a read-only query.
- Do not run this bootstrap until the production project mapping and restorable backups are confirmed.

## 3. Additional checks before migration approval

- Confirm every table has RLS enabled and review all grants, including default privileges.
- Verify `public.is_current_user_admin()` remains SECURITY INVOKER, has a fixed empty search_path, and is executable only by authenticated/service_role.
- Verify the signup trigger function is SECURITY DEFINER with an empty search_path and always writes role `user`.
- Confirm no policy permits customers to read another user's profile, watchlist, portfolio, or private identity data.
- Confirm `public.profile_identity` remains inaccessible to anon/authenticated and service_role only.
- Confirm private `avatars` ownership paths and public `featured-posters` read/write separation.
- Run SQL parsing and policy tests in a disposable staging database restored from backup before production.

## 4. Current evidence limitations

The GitHub `main` tree currently exposes `supabase/migrations/` but no `supabase/functions/` directory. Searches for the four deployed function names found only audit/runbook references, not source files. Therefore no Edge Function source has been reviewed or changed in this pass. Obtain the actual deployed source from the function deployment pipeline or a verified export before editing or redeploying.

## 5. Production safety status

No SQL has been applied. No Auth, Storage, Edge Function, or website deployment settings have been changed. A verified database restore point, separate Storage object backup, and confirmation that the website is backed by the inspected Supabase project remain prerequisites.
