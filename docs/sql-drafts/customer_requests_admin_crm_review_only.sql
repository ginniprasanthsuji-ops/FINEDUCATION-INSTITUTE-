-- REVIEW-ONLY DRAFT — DO NOT RUN IN PRODUCTION
-- FINEDUCATION INSTITUTE: Customer Requests + Admin CRM minimum schema
-- Intended location: docs/sql-drafts/ (deliberately outside supabase/migrations/)
-- Prepared: 2026-12-16
--
-- Preconditions before any execution:
-- 1) Confirm Supabase project jlxyprsbyoxxrzeemlag is the intended FINEDUCATION backend.
-- 2) Verify a fresh database backup AND a separate backup/export of Storage objects.
-- 3) Reconcile this draft against the live schema and migration ledger.
-- 4) Test on a separate non-production project; review grants/RLS as the actual DB owner.
-- 5) Obtain explicit approval to apply the reviewed migration.
--
-- This draft does not create KYC storage, accept identity documents, or store PAN,
-- Aadhaar, bank details, OTPs, passwords, or full folio numbers.
-- It is intentionally NOT in supabase/migrations and has NOT been applied.

begin;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to authenticated;

create table if not exists private.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id),
  constraint admin_users_created_by_not_self check (created_by is null or created_by <> user_id)
);

create table if not exists public.customer_requests (
  id uuid primary key default gen_random_uuid(),
  customer_user_id uuid not null references auth.users(id) on delete restrict,
  request_number text not null unique default ('FD-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10))),
  category text not null check (category in (
    'complaint', 'service_request', 'order_enquiry', 'itr_support',
    'sip_registration', 'sip_start', 'sip_pause', 'sip_date_change',
    'sip_topup', 'sip_enquiry'
  )),
  subject text not null check (char_length(trim(subject)) between 1 and 160),
  details text not null check (char_length(trim(details)) between 1 and 5000),
  form_data jsonb not null default '{}'::jsonb
    check (jsonb_typeof(form_data) = 'object' and pg_column_size(form_data) <= 8192),
  status text not null default 'submitted'
    check (status in ('submitted', 'in_review', 'waiting_for_customer', 'resolved', 'closed')),
  assigned_admin_id uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists customer_requests_customer_created_idx
  on public.customer_requests (customer_user_id, created_at desc);
create index if not exists customer_requests_status_created_idx
  on public.customer_requests (status, created_at desc);

create table if not exists private.customer_request_events (
  id bigint generated always as identity primary key,
  request_id uuid not null references public.customer_requests(id) on delete cascade,
  actor_user_id uuid references auth.users(id),
  event_type text not null check (event_type in ('submitted', 'status_changed')),
  old_status text,
  new_status text not null,
  created_at timestamptz not null default now()
);
create index if not exists customer_request_events_request_created_idx
  on private.customer_request_events (request_id, created_at desc);

create table if not exists private.customer_request_admin_notes (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customer_requests(id) on delete cascade,
  admin_user_id uuid not null references auth.users(id),
  note text not null check (char_length(trim(note)) between 1 and 4000),
  created_at timestamptz not null default now()
);
create index if not exists customer_request_admin_notes_request_created_idx
  on private.customer_request_admin_notes (request_id, created_at desc);

-- SECURITY DEFINER is narrowly scoped, has a fixed search_path, and returns only a boolean.
create or replace function private.is_active_admin()
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, private
as $$
  select exists (
    select 1
    from private.admin_users au
    where au.user_id = auth.uid()
      and au.active = true
  );
$$;
revoke all on function private.is_active_admin() from public, anon;
grant execute on function private.is_active_admin() to authenticated;

create or replace function private.touch_customer_request_updated_at()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
revoke all on function private.touch_customer_request_updated_at() from public, anon, authenticated;

create or replace function private.log_customer_request_event()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, private, public
as $$
begin
  if tg_op = 'INSERT' then
    insert into private.customer_request_events
      (request_id, actor_user_id, event_type, old_status, new_status)
    values
      (new.id, auth.uid(), 'submitted', null, new.status);
  elsif new.status is distinct from old.status then
    insert into private.customer_request_events
      (request_id, actor_user_id, event_type, old_status, new_status)
    values
      (new.id, auth.uid(), 'status_changed', old.status, new.status);
  end if;
  return new;
end;
$$;
revoke all on function private.log_customer_request_event() from public, anon, authenticated;

-- Status changes must pass the server-side transition matrix. The trigger above
-- records the old/new status in the private event table in the same transaction.
create or replace function public.admin_transition_customer_request(
  p_request_id uuid,
  p_new_status text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $function$
declare
  v_old_status text;
begin
  if auth.uid() is null or not private.is_active_admin() then
    raise exception using errcode = '42501', message = 'forbidden';
  end if;

  if p_new_status is null or p_new_status not in (
    'submitted', 'in_review', 'waiting_for_customer', 'resolved', 'closed'
  ) then
    raise exception using errcode = '22023', message = 'invalid_status';
  end if;

  select status
    into v_old_status
    from public.customer_requests
   where id = p_request_id
   for update;

  if not found then
    raise exception using errcode = 'P0002', message = 'not_found';
  end if;

  if not (
    (v_old_status = 'submitted' and p_new_status in ('in_review', 'closed'))
    or (v_old_status = 'in_review' and p_new_status in ('waiting_for_customer', 'resolved', 'closed'))
    or (v_old_status = 'waiting_for_customer' and p_new_status in ('in_review', 'closed'))
    or (v_old_status = 'resolved' and p_new_status = 'closed')
  ) then
    raise exception using errcode = '23514', message = 'invalid_status_transition';
  end if;

  update public.customer_requests
     set status = p_new_status
   where id = p_request_id;

  return p_new_status;
end;
$function$;
revoke all on function public.admin_transition_customer_request(uuid, text) from public, anon;
grant execute on function public.admin_transition_customer_request(uuid, text) to authenticated;

drop trigger if exists customer_requests_touch_updated_at on public.customer_requests;
create trigger customer_requests_touch_updated_at
before update on public.customer_requests
for each row execute function private.touch_customer_request_updated_at();

drop trigger if exists customer_requests_log_event on public.customer_requests;
create trigger customer_requests_log_event
after insert or update of status on public.customer_requests
for each row execute function private.log_customer_request_event();

alter table public.customer_requests enable row level security;
alter table private.admin_users enable row level security;
alter table private.customer_request_events enable row level security;
alter table private.customer_request_admin_notes enable row level security;

-- No anonymous access. Customers may submit and read only their own requests.
revoke all on public.customer_requests from public, anon, authenticated;
grant select on public.customer_requests to authenticated;
grant insert (customer_user_id, category, subject, details, form_data)
  on public.customer_requests to authenticated;
-- No direct UPDATE grant or UPDATE policy: status changes use the audited transition RPC.
-- Assignment updates remain disabled until a separate audited assignment RPC exists.

drop policy if exists customer_requests_read_own_or_admin on public.customer_requests;
create policy customer_requests_read_own_or_admin
on public.customer_requests for select to authenticated
using (customer_user_id = auth.uid() or private.is_active_admin());

drop policy if exists customer_requests_insert_own on public.customer_requests;
create policy customer_requests_insert_own
on public.customer_requests for insert to authenticated
with check (
  customer_user_id = auth.uid()
  and status = 'submitted'
  and assigned_admin_id is null
);

-- Deliberately no UPDATE policy at all. Direct table updates are denied to
-- customers and admins; admins must use the audited status-transition RPC.
drop policy if exists customer_requests_admin_update on public.customer_requests;

-- Admin membership is provisioned out-of-band by a trusted operator/service role only.
revoke all on private.admin_users from public, anon, authenticated;
grant select on private.admin_users to authenticated;
drop policy if exists admin_users_admin_read on private.admin_users;
create policy admin_users_admin_read
on private.admin_users for select to authenticated
using (private.is_active_admin());

-- Events and internal notes are visible only to active admins.
revoke all on private.customer_request_events from public, anon, authenticated;
grant select on private.customer_request_events to authenticated;
drop policy if exists customer_request_events_admin_read on private.customer_request_events;
create policy customer_request_events_admin_read
on private.customer_request_events for select to authenticated
using (private.is_active_admin());

revoke all on private.customer_request_admin_notes from public, anon, authenticated;
grant select, insert on private.customer_request_admin_notes to authenticated;
drop policy if exists customer_request_notes_admin_read on private.customer_request_admin_notes;
create policy customer_request_notes_admin_read
on private.customer_request_admin_notes for select to authenticated
using (private.is_active_admin());
drop policy if exists customer_request_notes_admin_insert on private.customer_request_admin_notes;
create policy customer_request_notes_admin_insert
on private.customer_request_admin_notes for insert to authenticated
with check (
  private.is_active_admin()
  and admin_user_id = auth.uid()
);


-- Database-level form_data validation: direct PostgREST inserts must obey the same
-- allow-list as the Edge Function. Do not rely on frontend/API validation alone.
create or replace function private.validate_customer_request_form_data()
returns trigger
language plpgsql
set search_path = pg_catalog, private
as $
declare
  item record;
  allowed_keys text[];
  key_name text;
  value_text text;
begin
  if (new.subject || ' ' || new.details) ~* '(^|[^A-Z0-9])[A-Z]{5}[0-9]{4}[A-Z]([^A-Z0-9]|$)'
     or (new.subject || ' ' || new.details) ~ '(^|[^0-9])[0-9]{12}([^0-9]|$)'
     or (new.subject || ' ' || new.details) ~* '(otp[[:space:]]*[:=-]?[[:space:]]*[0-9]{4,8}|password[[:space:]]*[:=-]|ifsc[[:space:]]*[:=-])' then
    raise exception using errcode = '22023', message = 'sensitive_data_not_allowed';
  end if;

  allowed_keys := case new.category
    when 'sip_registration' then array['sipNewFund','sipAmount','sipDate','sipDuration']
    when 'sip_start' then array['sipFundName','sipLastFour','sipStartMonth','sipStartAmount']
    when 'sip_pause' then array['sipFundName','sipLastFour','sipPauseMonth','sipPauseReason']
    when 'sip_date_change' then array['sipFundName','sipLastFour','sipCurrentDate','sipNewDate','sipEffectiveMonth']
    when 'sip_topup' then array['sipFundName','sipLastFour','sipCurrentAmount','sipNewAmount','sipEffectiveMonth']
    when 'itr_support' then array['itrYear','itrIncome']
    else array[]::text[]
  end;

  for item in select key, value from jsonb_each(new.form_data)
  loop
    key_name := item.key;
    if not (key_name = any(allowed_keys)) then
      raise exception using errcode = '22023', message = 'invalid_form_field';
    end if;

    if jsonb_typeof(item.value) not in ('string','number') then
      raise exception using errcode = '22023', message = 'invalid_form_value';
    end if;

    value_text := trim(both '"' from item.value::text);
    if char_length(value_text) > 160 then
      raise exception using errcode = '22023', message = 'form_value_too_long';
    end if;

    if key_name = 'sipLastFour' and value_text !~ '^[0-9]{4}

-- Operator-only bootstrap example (run separately after a trusted admin account exists):
-- INSERT INTO private.admin_users (user_id, active, created_by)
-- VALUES ('<AUTH_USER_UUID>', true, '<TRUSTED_OPERATOR_AUTH_UUID>');
--
-- Important review notes:
-- * Confirm no existing objects/policies/triggers conflict before applying.
-- * Direct UPDATE is neither granted nor permitted by an UPDATE policy. Admin
--   status changes must call public.admin_transition_customer_request(), which
--   enforces the transition matrix.
-- * Assignment changes are intentionally disabled until a separate audited
--   assignment RPC and assignment-history event are implemented.
-- * Customers cannot query private event rows directly. The customer-safe status
--   history RPC returns only event type, new status, and timestamp after ownership check.
-- * Rate limiting, abuse controls, request-number collision handling, notification
--   delivery, retention policy, and audit-log export are separate implementation work.
 then
      raise exception using errcode = '22023', message = 'invalid_folio_suffix';
    end if;

    -- Reject obvious identity/financial identifiers even if entered into an allowed text field.
    if value_text ~* '(^|[^A-Z0-9])[A-Z]{5}[0-9]{4}[A-Z]([^A-Z0-9]|$)'
       or value_text ~ '(^|[^0-9])[0-9]{12}([^0-9]|$)'
       or value_text ~* '(otp|password|aadhaar|pan card|bank account|ifsc)' then
      raise exception using errcode = '22023', message = 'sensitive_data_not_allowed';
    end if;
  end loop;

  return new;
end;
$;
revoke all on function private.validate_customer_request_form_data() from public, anon, authenticated;

drop trigger if exists customer_requests_validate_form_data on public.customer_requests;
create trigger customer_requests_validate_form_data
before insert or update of category, form_data on public.customer_requests
for each row execute function private.validate_customer_request_form_data();

-- Customer-safe timeline: returns only public status changes for a request owned
-- by the caller. Never exposes actor IDs, internal notes, or private event metadata.
create or replace function public.get_my_customer_request_status_history(p_request_id uuid)
returns table (event_type text, new_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'unauthorized';
  end if;

  if not exists (
    select 1 from public.customer_requests cr
    where cr.id = p_request_id and cr.customer_user_id = auth.uid()
  ) then
    raise exception using errcode = 'P0002', message = 'not_found';
  end if;

  return query
    select e.event_type, e.new_status, e.created_at
    from private.customer_request_events e
    where e.request_id = p_request_id
    order by e.created_at asc;
end;
$;
revoke all on function public.get_my_customer_request_status_history(uuid) from public, anon;
grant execute on function public.get_my_customer_request_status_history(uuid) to authenticated;


commit;

-- Operator-only bootstrap example (run separately after a trusted admin account exists):
-- INSERT INTO private.admin_users (user_id, active, created_by)
-- VALUES ('<AUTH_USER_UUID>', true, '<TRUSTED_OPERATOR_AUTH_UUID>');
--
-- Important review notes:
-- * Confirm no existing objects/policies/triggers conflict before applying.
-- * Direct UPDATE is not granted. Admin status changes must call
--   public.admin_transition_customer_request(), which enforces the transition matrix.
-- * Assignment changes are intentionally disabled until a separate audited
--   assignment RPC and assignment-history event are implemented.
-- * Customers cannot read private event history or admin notes in this minimum draft.
-- * A customer-facing status timeline should be added through a narrowly scoped,
--   ownership-checking RPC/view after product requirements are confirmed.
-- * Rate limiting, abuse controls, request-number collision handling, notification
--   delivery, retention policy, and audit-log export are separate implementation work.
