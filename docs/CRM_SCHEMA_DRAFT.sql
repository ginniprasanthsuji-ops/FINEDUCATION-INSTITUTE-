-- FINEDUCATION INSTITUTE CRM CORE — DESIGN DRAFT ONLY
-- This is NOT an executable migration. It is a review artifact.
-- Do not run in production. Convert to a timestamped migration only after:
-- (1) Supabase project mapping is verified, (2) backup/restore is proven,
-- (3) role/bootstrap policy is approved, and (4) disposable staging tests pass.
--
-- Intended platform: existing FINEDUCATION-INSTITUTE Main repository.
-- Auth provider assumption: Supabase Auth. This assumption is NOT yet verified
-- against the deployed public website.

begin;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- Staff membership is independent from customer profiles. A user gets no CRM
-- access unless an owner-controlled process inserts a row here.
create table if not exists public.crm_staff (
  user_id uuid primary key references auth.users(id) on delete restrict,
  full_name text not null default '',
  role text not null check (role in ('super_admin','admin','manager','rm','staff','auditor')),
  reports_to uuid references public.crm_staff(user_id) on delete restrict,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null,
  check (reports_to is null or reports_to <> user_id)
);

create index if not exists crm_staff_reports_to_idx on public.crm_staff(reports_to);
create index if not exists crm_staff_role_active_idx on public.crm_staff(role,is_active);

create table if not exists public.crm_customers (
  id uuid primary key default gen_random_uuid(),
  display_name text not null,
  phone text,
  email text,
  consent_at timestamptz,
  consent_version text,
  assigned_to uuid references public.crm_staff(user_id) on delete set null,
  created_by uuid not null references public.crm_staff(user_id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists crm_customers_assigned_idx on public.crm_customers(assigned_to,created_at desc);
create index if not exists crm_customers_phone_idx on public.crm_customers(phone);

create table if not exists public.crm_leads (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid references public.crm_customers(id) on delete set null,
  product text not null check (product in ('mutual_funds','loans','insurance','credit_cards','financial_education')),
  reference text not null check (length(trim(reference)) between 1 and 120),
  status text not null default 'New' check (status in ('New','Contacted','Documents_Pending','Submitted','Approved','Rejected','Completed','On_Hold')),
  source text,
  assigned_to uuid references public.crm_staff(user_id) on delete set null,
  created_by uuid not null references public.crm_staff(user_id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists crm_leads_assigned_status_idx on public.crm_leads(assigned_to,status,created_at desc);
create index if not exists crm_leads_reference_idx on public.crm_leads(reference);

create table if not exists public.crm_commissions (
  id uuid primary key default gen_random_uuid(),
  lead_id uuid references public.crm_leads(id) on delete set null,
  reference text not null,
  due_amount numeric(14,2) not null default 0 check (due_amount >= 0),
  received_amount numeric(14,2) not null default 0 check (received_amount >= 0 and received_amount <= due_amount),
  currency char(3) not null default 'INR' check (currency = 'INR'),
  status text generated always as (
    case when received_amount = 0 then 'due'
         when received_amount < due_amount then 'partially_received'
         else 'received' end
  ) stored,
  assigned_to uuid references public.crm_staff(user_id) on delete set null,
  recorded_by uuid not null references public.crm_staff(user_id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists crm_commissions_assigned_idx on public.crm_commissions(assigned_to,created_at desc);

create table if not exists public.crm_referral_clicks (
  id uuid primary key default gen_random_uuid(),
  product text not null check (product in ('mutual_funds','loans','insurance','credit_cards')),
  source text,
  occurred_at timestamptz not null default now(),
  legacy_source_id text unique
);

create index if not exists crm_referral_product_date_idx on public.crm_referral_clicks(product,occurred_at desc);

create table if not exists public.crm_fuel_prices (
  city_key text primary key,
  city_name text not null,
  petrol numeric(10,2) not null check (petrol > 0),
  diesel numeric(10,2) not null check (diesel > 0),
  updated_by uuid not null references public.crm_staff(user_id) on delete restrict,
  updated_at timestamptz not null default now()
);

create table if not exists public.crm_audit_logs (
  id bigint generated always as identity primary key,
  actor_id uuid references auth.users(id) on delete set null,
  action text not null,
  entity text not null,
  entity_id text,
  metadata jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null default now()
);

create index if not exists crm_audit_entity_idx on public.crm_audit_logs(entity,entity_id,occurred_at desc);
create index if not exists crm_audit_actor_idx on public.crm_audit_logs(actor_id,occurred_at desc);

-- Helper functions are SECURITY DEFINER with an empty search_path and are
-- executable only by authenticated users. They expose boolean checks, not data.
create or replace function private.crm_is_active_staff()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.crm_staff s
    where s.user_id = (select auth.uid()) and s.is_active
  );
$$;

create or replace function private.crm_is_admin()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.crm_staff s
    where s.user_id = (select auth.uid())
      and s.is_active and s.role in ('super_admin','admin')
  );
$$;

create or replace function private.crm_can_access_staff(target_user uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.crm_staff me
    left join public.crm_staff direct_report
      on direct_report.reports_to = me.user_id and direct_report.is_active
    where me.user_id = (select auth.uid())
      and me.is_active
      and (
        me.role in ('super_admin','admin','auditor')
        or target_user = me.user_id
        or direct_report.user_id = target_user
      )
  );
$$;

revoke all on function private.crm_is_active_staff() from public,anon,authenticated;
revoke all on function private.crm_is_admin() from public,anon,authenticated;
revoke all on function private.crm_can_access_staff(uuid) from public,anon,authenticated;
grant usage on schema private to authenticated;
grant execute on function private.crm_is_active_staff() to authenticated;
grant execute on function private.crm_is_admin() to authenticated;
grant execute on function private.crm_can_access_staff(uuid) to authenticated;

alter table public.crm_staff enable row level security;
alter table public.crm_customers enable row level security;
alter table public.crm_leads enable row level security;
alter table public.crm_commissions enable row level security;
alter table public.crm_referral_clicks enable row level security;
alter table public.crm_fuel_prices enable row level security;
alter table public.crm_audit_logs enable row level security;

revoke all on public.crm_staff,public.crm_customers,public.crm_leads,
  public.crm_commissions,public.crm_referral_clicks,public.crm_fuel_prices,
  public.crm_audit_logs from public,anon,authenticated;

grant select on public.crm_staff to authenticated;
grant select,insert,update on public.crm_customers,public.crm_leads to authenticated;
grant select,insert,update on public.crm_commissions to authenticated;
grant select on public.crm_referral_clicks,public.crm_fuel_prices,public.crm_audit_logs to authenticated;
grant insert on public.crm_referral_clicks to service_role;

-- Initial policies: only active CRM staff can enter CRM; admin scope is global;
-- Referral click events and audit rows are server-written, not trusted browser writes.
-- Commission creation/adjustment is restricted to Admin/Super Admin for ledger integrity.
-- non-admin scope is own + direct reports. Deep hierarchy needs a tested recursive
-- helper before enabling multi-level team visibility.
create policy crm_staff_read_scope on public.crm_staff for select to authenticated
  using (private.crm_can_access_staff(user_id));
create policy crm_staff_admin_manage on public.crm_staff for all to authenticated
  using (private.crm_is_admin()) with check (private.crm_is_admin());

create policy crm_customers_read_scope on public.crm_customers for select to authenticated
  using (private.crm_can_access_staff(assigned_to) or created_by = (select auth.uid()));
create policy crm_customers_insert_staff on public.crm_customers for insert to authenticated
  with check (private.crm_is_active_staff() and created_by = (select auth.uid())
    and private.crm_can_access_staff(assigned_to));
create policy crm_customers_update_scope on public.crm_customers for update to authenticated
  using (private.crm_can_access_staff(assigned_to) or created_by = (select auth.uid()))
  with check (private.crm_can_access_staff(assigned_to) or created_by = (select auth.uid()));

create policy crm_leads_read_scope on public.crm_leads for select to authenticated
  using (private.crm_can_access_staff(assigned_to) or created_by = (select auth.uid()));
create policy crm_leads_insert_staff on public.crm_leads for insert to authenticated
  with check (private.crm_is_active_staff() and created_by = (select auth.uid())
    and private.crm_can_access_staff(assigned_to));
create policy crm_leads_update_scope on public.crm_leads for update to authenticated
  using (private.crm_can_access_staff(assigned_to) or created_by = (select auth.uid()))
  with check (private.crm_can_access_staff(assigned_to) or created_by = (select auth.uid()));

create policy crm_commissions_read_scope on public.crm_commissions for select to authenticated
  using (private.crm_can_access_staff(assigned_to) or recorded_by = (select auth.uid()));
create policy crm_commissions_admin_insert on public.crm_commissions for insert to authenticated
  with check (private.crm_is_admin() and recorded_by = (select auth.uid())
    and private.crm_can_access_staff(assigned_to));
create policy crm_commissions_admin_update on public.crm_commissions for update to authenticated
  using (private.crm_is_admin())
  with check (private.crm_is_admin());

create policy crm_referral_clicks_read_staff on public.crm_referral_clicks for select to authenticated
  using (private.crm_is_active_staff());
-- Referral events must be written by trusted server-side tracking only.
-- Never accept client-submitted click events as verified analytics.

create policy crm_fuel_prices_read_staff on public.crm_fuel_prices for select to authenticated
  using (private.crm_is_active_staff());
create policy crm_fuel_prices_admin_manage on public.crm_fuel_prices for all to authenticated
  using (private.crm_is_admin()) with check (private.crm_is_admin());

create policy crm_audit_read_admin on public.crm_audit_logs for select to authenticated
  using (private.crm_is_admin());
revoke insert,update,delete on public.crm_audit_logs from authenticated;
grant insert on public.crm_audit_logs to service_role;
revoke insert,update,delete on public.crm_referral_clicks from anon,authenticated;

comment on schema private is 'Private FINEDUCATION helper functions; never expose to anon.';
comment on table public.crm_staff is 'CRM role membership. Provision only through owner-controlled admin process.';
comment on table public.crm_customers is 'Private CRM customer records; access controlled by staff assignment.';
comment on table public.crm_leads is 'CRM lead pipeline; access controlled by staff assignment.';
comment on table public.crm_commissions is 'CRM commission ledger; INR amounts stored as numeric.';
comment on table public.crm_audit_logs is 'Append-only audit trail; writes should be performed by trusted server code.';

rollback;

-- End of draft. Transaction is intentionally rolled back so accidental execution
-- does not persist schema objects. Remove the rollback only after formal review
-- and conversion into a real migration.