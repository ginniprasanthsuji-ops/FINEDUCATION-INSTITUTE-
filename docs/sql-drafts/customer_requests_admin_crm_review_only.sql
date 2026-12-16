-- REVIEW-ONLY DRAFT — DO NOT RUN IN PRODUCTION
-- FINEDUCATION INSTITUTE: Customer Requests + Admin CRM minimum schema
-- Prepared: 2026-12-16
-- This file is deliberately outside supabase/migrations/.
--
-- Preconditions before any execution:
-- 1) Confirm the intended FINEDUCATION Supabase project ID.
-- 2) Verify a fresh database backup AND a separate Storage-object backup/export.
-- 3) Reconcile this draft with the live schema and migration ledger.
-- 4) Test on a disposable non-production project with synthetic accounts.
-- 5) Confirm private is NOT in the Data API exposed-schema list.
-- 6) Obtain explicit release approval before production execution.
--
-- This draft does not create KYC storage, accept identity documents, or store
-- PAN, Aadhaar, bank details, OTPs, passwords, or full folio numbers.

begin;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to authenticated;

create table if not exists private.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id),
  constraint admin_users_created_by_not_self
    check (created_by is null or created_by <> user_id)
);

create table if not exists public.customer_requests (
  id uuid primary key default gen_random_uuid(),
  customer_user_id uuid not null references auth.users(id) on delete restrict,
  request_number text not null unique
    default ('FD-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10))),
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
  on private.customer_request_events (request_id, created_at asc);

create table if not exists private.customer_request_admin_notes (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customer_requests(id) on delete cascade,
  admin_user_id uuid not null references auth.users(id),
  note text not null check (char_length(trim(note)) between 1 and 4000),
  created_at timestamptz not null default now()
);
create index if not exists customer_request_admin_notes_request_created_idx
  on private.customer_request_admin_notes (request_id, created_at desc);

-- Persistent idempotency and per-user request rate limit state.
-- Access is only through the SECURITY DEFINER create RPC below.
create table if not exists private.customer_request_idempotency (
  customer_user_id uuid not null references auth.users(id) on delete cascade,
  idempotency_key uuid not null,
  payload_fingerprint text not null,
  request_id uuid references public.customer_requests(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (customer_user_id, idempotency_key)
);

create table if not exists private.customer_request_rate_limits (
  customer_user_id uuid primary key references auth.users(id) on delete cascade,
  window_started_at timestamptz not null,
  request_count integer not null check (request_count >= 0)
);

-- Internal authorization helper: boolean only, fixed search_path.
create or replace function private.is_active_admin()
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, private
as $is_admin$
  select exists (
    select 1 from private.admin_users au
    where au.user_id = auth.uid() and au.active = true
  );
$is_admin$;
revoke all on function private.is_active_admin() from public, anon;
grant execute on function private.is_active_admin() to authenticated;

create or replace function private.touch_customer_request_updated_at()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $touch$
begin
  new.updated_at := now();
  return new;
end;
$touch$;
revoke all on function private.touch_customer_request_updated_at() from public, anon, authenticated;

create or replace function private.log_customer_request_event()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, private, public
as $event$
begin
  if tg_op = 'INSERT' then
    insert into private.customer_request_events
      (request_id, actor_user_id, event_type, old_status, new_status)
    values (new.id, auth.uid(), 'submitted', null, new.status);
  elsif new.status is distinct from old.status then
    insert into private.customer_request_events
      (request_id, actor_user_id, event_type, old_status, new_status)
    values (new.id, auth.uid(), 'status_changed', old.status, new.status);
  end if;
  return new;
end;
$event$;
revoke all on function private.log_customer_request_event() from public, anon, authenticated;

-- Enforce the category-specific form allow-list even for direct table inserts.
-- Keys below match the current static Help Desk input names in index.html.
create or replace function private.validate_customer_request_form_data()
returns trigger
language plpgsql
set search_path = pg_catalog, private
as $validate$
declare
  item record;
  allowed_keys text[];
  required_keys text[];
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

  required_keys := case new.category
    when 'sip_registration' then array['sipAmount']
    when 'sip_start' then array['sipStartMonth','sipStartAmount']
    when 'sip_pause' then array['sipPauseMonth']
    when 'sip_date_change' then array['sipCurrentDate','sipNewDate','sipEffectiveMonth']
    when 'sip_topup' then array['sipCurrentAmount','sipNewAmount','sipEffectiveMonth']
    when 'itr_support' then array['itrYear','itrIncome']
    else array[]::text[]
  end;

  if exists (
    select 1 from unnest(required_keys) as required_key
    where not (new.form_data ? required_key)
       or nullif(trim(new.form_data ->> required_key), '') is null
  ) then
    raise exception using errcode = '22023', message = 'required_form_field_missing';
  end if;

  if new.category in ('sip_registration', 'sip_start', 'sip_topup') then
    value_text := new.form_data ->> case new.category
      when 'sip_registration' then 'sipAmount'
      when 'sip_start' then 'sipStartAmount'
      else 'sipNewAmount' end;
    if value_text !~ '^[0-9]+([.][0-9]{1,2})?  loop
    if not (item.key = any(allowed_keys)) then
      raise exception using errcode = '22023', message = 'invalid_form_field';
    end if;

    if jsonb_typeof(item.value) not in ('string', 'number') then
      raise exception using errcode = '22023', message = 'invalid_form_value';
    end if;

    value_text := item.value #>> '{}';
    if char_length(value_text) > 160 then
      raise exception using errcode = '22023', message = 'form_value_too_long';
    end if;

    if item.key = 'sipLastFour' and value_text !~ '^[0-9]{4}$' then
      raise exception using errcode = '22023', message = 'invalid_folio_suffix';
    end if;

    if value_text ~* '(^|[^A-Z0-9])[A-Z]{5}[0-9]{4}[A-Z]([^A-Z0-9]|$)'
       or value_text ~ '(^|[^0-9])[0-9]{12}([^0-9]|$)'
       or value_text ~* '(otp|password|aadhaar|pan card|bank account|ifsc)' then
      raise exception using errcode = '22023', message = 'sensitive_data_not_allowed';
    end if;
  end loop;

  return new;
end;
$validate$;
revoke all on function private.validate_customer_request_form_data() from public, anon, authenticated;

-- Admin-only status transition. The update and audit trigger share one transaction.
create or replace function public.admin_transition_customer_request(
  p_request_id uuid,
  p_new_status text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $transition$
declare
  v_old_status text;
begin
  if auth.uid() is null or not private.is_active_admin() then
    raise exception using errcode = '42501', message = 'forbidden';
  end if;

  if p_new_status is null or p_new_status not in
    ('submitted', 'in_review', 'waiting_for_customer', 'resolved', 'closed') then
    raise exception using errcode = '22023', message = 'invalid_status';
  end if;

  select status into v_old_status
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
$transition$;
revoke all on function public.admin_transition_customer_request(uuid, text) from public, anon;
grant execute on function public.admin_transition_customer_request(uuid, text) to authenticated;

-- Atomic customer request creation with durable idempotency and a database rate limit.
-- One fixed 10-minute window per customer; maximum 5 new requests per window.
create or replace function public.create_customer_request(
  p_idempotency_key uuid,
  p_category text,
  p_subject text,
  p_details text,
  p_form_data jsonb default '{}'::jsonb
)
returns table (
  request_id uuid,
  request_number text,
  request_status text,
  request_created_at timestamptz,
  idempotent_replay boolean
)
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $create_request$
declare
  v_user_id uuid := auth.uid();
  v_existing_request_id uuid;
  v_existing_fingerprint text;
  v_fingerprint text;
  v_request_id uuid;
  v_request_number text;
  v_status text;
  v_created_at timestamptz;
  v_inserted integer;
  v_count integer;
  v_window_started_at timestamptz;
begin
  if v_user_id is null then
    raise exception using errcode = '42501', message = 'unauthorized';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'idempotency_key_required';
  end if;

  -- Validate before claiming the idempotency key.
  if p_category is null or p_category not in (
    'complaint', 'service_request', 'order_enquiry', 'itr_support',
    'sip_registration', 'sip_start', 'sip_pause', 'sip_date_change',
    'sip_topup', 'sip_enquiry'
  ) then
    raise exception using errcode = '22023', message = 'invalid_category';
  end if;
  if p_subject is null or char_length(trim(p_subject)) not between 1 and 160
     or p_details is null or char_length(trim(p_details)) not between 1 and 5000 then
    raise exception using errcode = '22023', message = 'invalid_request_text';
  end if;
  if p_form_data is null or jsonb_typeof(p_form_data) <> 'object'
     or pg_column_size(p_form_data) > 8192 then
    raise exception using errcode = '22023', message = 'invalid_form_data';
  end if;

  v_fingerprint := md5(jsonb_build_object(
    'category', p_category,
    'subject', trim(p_subject),
    'details', trim(p_details),
    'form_data', p_form_data
  )::text);

  insert into private.customer_request_idempotency
    (customer_user_id, idempotency_key, payload_fingerprint, request_id)
  values (v_user_id, p_idempotency_key, v_fingerprint, null)
  on conflict (customer_user_id, idempotency_key) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    select i.request_id, i.payload_fingerprint
    into v_existing_request_id, v_existing_fingerprint
    from private.customer_request_idempotency i
    where i.customer_user_id = v_user_id
      and i.idempotency_key = p_idempotency_key;

    if v_existing_fingerprint is distinct from v_fingerprint then
      raise exception using errcode = '22023', message = 'idempotency_key_payload_mismatch';
    end if;
    if v_existing_request_id is null then
      raise exception using errcode = '40001', message = 'request_in_progress_retry';
    end if;

    return query
    select cr.id, cr.request_number, cr.status, cr.created_at, true
    from public.customer_requests cr
    where cr.id = v_existing_request_id
      and cr.customer_user_id = v_user_id;
    return;
  end if;

  -- Serialize rate accounting for this user to avoid concurrent bypass.
  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));

  insert into private.customer_request_rate_limits
    (customer_user_id, window_started_at, request_count)
  values (v_user_id, now(), 1)
  on conflict (customer_user_id) do update
  set window_started_at = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then now()
        else private.customer_request_rate_limits.window_started_at
      end,
      request_count = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then 1
        else private.customer_request_rate_limits.request_count + 1
      end
  returning request_count, window_started_at
  into v_count, v_window_started_at;

  if v_count > 5 then
    raise exception using errcode = 'P0001', message = 'rate_limited';
  end if;

  insert into public.customer_requests
    (customer_user_id, category, subject, details, form_data)
  values
    (v_user_id, p_category, trim(p_subject), trim(p_details), p_form_data)
  returning id, customer_requests.request_number, customer_requests.status, customer_requests.created_at
  into v_request_id, v_request_number, v_status, v_created_at;

  update private.customer_request_idempotency
  set request_id = v_request_id
  where customer_user_id = v_user_id
    and idempotency_key = p_idempotency_key;

  return query select v_request_id, v_request_number, v_status, v_created_at, false;
end;
$create_request$;
revoke all on function public.create_customer_request(uuid, text, text, text, jsonb) from public, anon;
grant execute on function public.create_customer_request(uuid, text, text, text, jsonb) to authenticated;

-- Customer-safe status history: own request only; no actor IDs or private notes.
create or replace function public.get_my_customer_request_status_history(p_request_id uuid)
returns table (event_type text, new_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $history$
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
$history$;
revoke all on function public.get_my_customer_request_status_history(uuid) from public, anon;
grant execute on function public.get_my_customer_request_status_history(uuid) to authenticated;

drop trigger if exists customer_requests_touch_updated_at on public.customer_requests;
create trigger customer_requests_touch_updated_at
before update on public.customer_requests
for each row execute function private.touch_customer_request_updated_at();

drop trigger if exists customer_requests_log_event on public.customer_requests;
create trigger customer_requests_log_event
after insert or update of status on public.customer_requests
for each row execute function private.log_customer_request_event();

drop trigger if exists customer_requests_validate_form_data on public.customer_requests;
create trigger customer_requests_validate_form_data
before insert or update of category, form_data on public.customer_requests
for each row execute function private.validate_customer_request_form_data();

alter table public.customer_requests enable row level security;
alter table private.admin_users enable row level security;
alter table private.customer_request_events enable row level security;
alter table private.customer_request_admin_notes enable row level security;

revoke all on public.customer_requests from public, anon, authenticated;
grant select on public.customer_requests to authenticated;
-- Customer inserts are only allowed through public.create_customer_request().

drop policy if exists customer_requests_read_own_or_admin on public.customer_requests;
create policy customer_requests_read_own_or_admin
on public.customer_requests for select to authenticated
using (customer_user_id = auth.uid() or private.is_active_admin());

drop policy if exists customer_requests_insert_own on public.customer_requests;
-- No direct INSERT policy: the authenticated customer uses the validated RPC.

-- No direct UPDATE grant or policy. Status updates must use the audited RPC.
drop policy if exists customer_requests_admin_update on public.customer_requests;

-- Private tables have no client-role table grants. Admin Edge Functions must
-- verify active membership first and use server-side credentials for admin reads.
revoke all on private.admin_users from public, anon, authenticated;
revoke all on private.customer_request_events from public, anon, authenticated;
revoke all on private.customer_request_admin_notes from public, anon, authenticated;
revoke all on private.customer_request_idempotency from public, anon, authenticated;
revoke all on private.customer_request_rate_limits from public, anon, authenticated;

commit;

-- Trusted operator bootstrap is a separate, manually reviewed operation:
-- INSERT INTO private.admin_users (user_id, active, created_by)
-- VALUES ('<ADMIN_AUTH_USER_UUID>', true, '<TRUSTED_OPERATOR_AUTH_UUID>');
--
-- Remaining separate controls: admin note RPC/Edge Function, retention,
-- notification delivery, and abuse monitoring. The create RPC enforces a basic
-- per-user database rate limit; edge/WAF abuse controls are still recommended.
 then
      raise exception using errcode = '22023', message = 'invalid_sip_amount';
    end if;
    if value_text::numeric < 100 or value_text::numeric > 10000000 then
      raise exception using errcode = '22023', message = 'invalid_sip_amount';
    end if;
  end if;

  if new.category = 'sip_topup' then
    value_text := new.form_data ->> 'sipCurrentAmount';
    if value_text !~ '^[0-9]+([.][0-9]{1,2})?  loop
    if not (item.key = any(allowed_keys)) then
      raise exception using errcode = '22023', message = 'invalid_form_field';
    end if;

    if jsonb_typeof(item.value) not in ('string', 'number') then
      raise exception using errcode = '22023', message = 'invalid_form_value';
    end if;

    value_text := trim(both '"' from item.value::text);
    if char_length(value_text) > 160 then
      raise exception using errcode = '22023', message = 'form_value_too_long';
    end if;

    if item.key = 'sipLastFour' and value_text !~ '^[0-9]{4}$' then
      raise exception using errcode = '22023', message = 'invalid_folio_suffix';
    end if;

    if value_text ~* '(^|[^A-Z0-9])[A-Z]{5}[0-9]{4}[A-Z]([^A-Z0-9]|$)'
       or value_text ~ '(^|[^0-9])[0-9]{12}([^0-9]|$)'
       or value_text ~* '(otp|password|aadhaar|pan card|bank account|ifsc)' then
      raise exception using errcode = '22023', message = 'sensitive_data_not_allowed';
    end if;
  end loop;

  return new;
end;
$validate$;
revoke all on function private.validate_customer_request_form_data() from public, anon, authenticated;

-- Admin-only status transition. The update and audit trigger share one transaction.
create or replace function public.admin_transition_customer_request(
  p_request_id uuid,
  p_new_status text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $transition$
declare
  v_old_status text;
begin
  if auth.uid() is null or not private.is_active_admin() then
    raise exception using errcode = '42501', message = 'forbidden';
  end if;

  if p_new_status is null or p_new_status not in
    ('submitted', 'in_review', 'waiting_for_customer', 'resolved', 'closed') then
    raise exception using errcode = '22023', message = 'invalid_status';
  end if;

  select status into v_old_status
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
$transition$;
revoke all on function public.admin_transition_customer_request(uuid, text) from public, anon;
grant execute on function public.admin_transition_customer_request(uuid, text) to authenticated;

-- Atomic customer request creation with durable idempotency and a database rate limit.
-- One fixed 10-minute window per customer; maximum 5 new requests per window.
create or replace function public.create_customer_request(
  p_idempotency_key uuid,
  p_category text,
  p_subject text,
  p_details text,
  p_form_data jsonb default '{}'::jsonb
)
returns table (
  request_id uuid,
  request_number text,
  request_status text,
  request_created_at timestamptz,
  idempotent_replay boolean
)
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $create_request$
declare
  v_user_id uuid := auth.uid();
  v_existing_request_id uuid;
  v_existing_fingerprint text;
  v_fingerprint text;
  v_request_id uuid;
  v_request_number text;
  v_status text;
  v_created_at timestamptz;
  v_inserted integer;
  v_count integer;
  v_window_started_at timestamptz;
begin
  if v_user_id is null then
    raise exception using errcode = '42501', message = 'unauthorized';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'idempotency_key_required';
  end if;

  -- Validate before claiming the idempotency key.
  if p_category is null or p_category not in (
    'complaint', 'service_request', 'order_enquiry', 'itr_support',
    'sip_registration', 'sip_start', 'sip_pause', 'sip_date_change',
    'sip_topup', 'sip_enquiry'
  ) then
    raise exception using errcode = '22023', message = 'invalid_category';
  end if;
  if p_subject is null or char_length(trim(p_subject)) not between 1 and 160
     or p_details is null or char_length(trim(p_details)) not between 1 and 5000 then
    raise exception using errcode = '22023', message = 'invalid_request_text';
  end if;
  if p_form_data is null or jsonb_typeof(p_form_data) <> 'object'
     or pg_column_size(p_form_data) > 8192 then
    raise exception using errcode = '22023', message = 'invalid_form_data';
  end if;

  v_fingerprint := md5(jsonb_build_object(
    'category', p_category,
    'subject', trim(p_subject),
    'details', trim(p_details),
    'form_data', p_form_data
  )::text);

  insert into private.customer_request_idempotency
    (customer_user_id, idempotency_key, payload_fingerprint, request_id)
  values (v_user_id, p_idempotency_key, v_fingerprint, null)
  on conflict (customer_user_id, idempotency_key) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    select i.request_id, i.payload_fingerprint
    into v_existing_request_id, v_existing_fingerprint
    from private.customer_request_idempotency i
    where i.customer_user_id = v_user_id
      and i.idempotency_key = p_idempotency_key;

    if v_existing_fingerprint is distinct from v_fingerprint then
      raise exception using errcode = '22023', message = 'idempotency_key_payload_mismatch';
    end if;
    if v_existing_request_id is null then
      raise exception using errcode = '40001', message = 'request_in_progress_retry';
    end if;

    return query
    select cr.id, cr.request_number, cr.status, cr.created_at, true
    from public.customer_requests cr
    where cr.id = v_existing_request_id
      and cr.customer_user_id = v_user_id;
    return;
  end if;

  -- Serialize rate accounting for this user to avoid concurrent bypass.
  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));

  insert into private.customer_request_rate_limits
    (customer_user_id, window_started_at, request_count)
  values (v_user_id, now(), 1)
  on conflict (customer_user_id) do update
  set window_started_at = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then now()
        else private.customer_request_rate_limits.window_started_at
      end,
      request_count = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then 1
        else private.customer_request_rate_limits.request_count + 1
      end
  returning request_count, window_started_at
  into v_count, v_window_started_at;

  if v_count > 5 then
    raise exception using errcode = 'P0001', message = 'rate_limited';
  end if;

  insert into public.customer_requests
    (customer_user_id, category, subject, details, form_data)
  values
    (v_user_id, p_category, trim(p_subject), trim(p_details), p_form_data)
  returning id, customer_requests.request_number, customer_requests.status, customer_requests.created_at
  into v_request_id, v_request_number, v_status, v_created_at;

  update private.customer_request_idempotency
  set request_id = v_request_id
  where customer_user_id = v_user_id
    and idempotency_key = p_idempotency_key;

  return query select v_request_id, v_request_number, v_status, v_created_at, false;
end;
$create_request$;
revoke all on function public.create_customer_request(uuid, text, text, text, jsonb) from public, anon;
grant execute on function public.create_customer_request(uuid, text, text, text, jsonb) to authenticated;

-- Customer-safe status history: own request only; no actor IDs or private notes.
create or replace function public.get_my_customer_request_status_history(p_request_id uuid)
returns table (event_type text, new_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $history$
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
$history$;
revoke all on function public.get_my_customer_request_status_history(uuid) from public, anon;
grant execute on function public.get_my_customer_request_status_history(uuid) to authenticated;

drop trigger if exists customer_requests_touch_updated_at on public.customer_requests;
create trigger customer_requests_touch_updated_at
before update on public.customer_requests
for each row execute function private.touch_customer_request_updated_at();

drop trigger if exists customer_requests_log_event on public.customer_requests;
create trigger customer_requests_log_event
after insert or update of status on public.customer_requests
for each row execute function private.log_customer_request_event();

drop trigger if exists customer_requests_validate_form_data on public.customer_requests;
create trigger customer_requests_validate_form_data
before insert or update of category, form_data on public.customer_requests
for each row execute function private.validate_customer_request_form_data();

alter table public.customer_requests enable row level security;
alter table private.admin_users enable row level security;
alter table private.customer_request_events enable row level security;
alter table private.customer_request_admin_notes enable row level security;

revoke all on public.customer_requests from public, anon, authenticated;
grant select on public.customer_requests to authenticated;
-- Customer inserts are only allowed through public.create_customer_request().

drop policy if exists customer_requests_read_own_or_admin on public.customer_requests;
create policy customer_requests_read_own_or_admin
on public.customer_requests for select to authenticated
using (customer_user_id = auth.uid() or private.is_active_admin());

drop policy if exists customer_requests_insert_own on public.customer_requests;
-- No direct INSERT policy: the authenticated customer uses the validated RPC.

-- No direct UPDATE grant or policy. Status updates must use the audited RPC.
drop policy if exists customer_requests_admin_update on public.customer_requests;

-- Private tables have no client-role table grants. Admin Edge Functions must
-- verify active membership first and use server-side credentials for admin reads.
revoke all on private.admin_users from public, anon, authenticated;
revoke all on private.customer_request_events from public, anon, authenticated;
revoke all on private.customer_request_admin_notes from public, anon, authenticated;
revoke all on private.customer_request_idempotency from public, anon, authenticated;
revoke all on private.customer_request_rate_limits from public, anon, authenticated;

commit;

-- Trusted operator bootstrap is a separate, manually reviewed operation:
-- INSERT INTO private.admin_users (user_id, active, created_by)
-- VALUES ('<ADMIN_AUTH_USER_UUID>', true, '<TRUSTED_OPERATOR_AUTH_UUID>');
--
-- Remaining separate controls: admin note RPC/Edge Function, retention,
-- notification delivery, and abuse monitoring. The create RPC enforces a basic
-- per-user database rate limit; edge/WAF abuse controls are still recommended.
 then
      raise exception using errcode = '22023', message = 'invalid_current_sip_amount';
    end if;
    if value_text::numeric < 100 or value_text::numeric > 10000000 then
      raise exception using errcode = '22023', message = 'invalid_current_sip_amount';
    end if;
  end if;

  if new.category = 'sip_registration'
     and nullif(new.form_data ->> 'sipDate', '') is not null
     and (new.form_data ->> 'sipDate') !~ '^([1-9]|1[0-9]|2[0-8])  loop
    if not (item.key = any(allowed_keys)) then
      raise exception using errcode = '22023', message = 'invalid_form_field';
    end if;

    if jsonb_typeof(item.value) not in ('string', 'number') then
      raise exception using errcode = '22023', message = 'invalid_form_value';
    end if;

    value_text := trim(both '"' from item.value::text);
    if char_length(value_text) > 160 then
      raise exception using errcode = '22023', message = 'form_value_too_long';
    end if;

    if item.key = 'sipLastFour' and value_text !~ '^[0-9]{4}$' then
      raise exception using errcode = '22023', message = 'invalid_folio_suffix';
    end if;

    if value_text ~* '(^|[^A-Z0-9])[A-Z]{5}[0-9]{4}[A-Z]([^A-Z0-9]|$)'
       or value_text ~ '(^|[^0-9])[0-9]{12}([^0-9]|$)'
       or value_text ~* '(otp|password|aadhaar|pan card|bank account|ifsc)' then
      raise exception using errcode = '22023', message = 'sensitive_data_not_allowed';
    end if;
  end loop;

  return new;
end;
$validate$;
revoke all on function private.validate_customer_request_form_data() from public, anon, authenticated;

-- Admin-only status transition. The update and audit trigger share one transaction.
create or replace function public.admin_transition_customer_request(
  p_request_id uuid,
  p_new_status text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $transition$
declare
  v_old_status text;
begin
  if auth.uid() is null or not private.is_active_admin() then
    raise exception using errcode = '42501', message = 'forbidden';
  end if;

  if p_new_status is null or p_new_status not in
    ('submitted', 'in_review', 'waiting_for_customer', 'resolved', 'closed') then
    raise exception using errcode = '22023', message = 'invalid_status';
  end if;

  select status into v_old_status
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
$transition$;
revoke all on function public.admin_transition_customer_request(uuid, text) from public, anon;
grant execute on function public.admin_transition_customer_request(uuid, text) to authenticated;

-- Atomic customer request creation with durable idempotency and a database rate limit.
-- One fixed 10-minute window per customer; maximum 5 new requests per window.
create or replace function public.create_customer_request(
  p_idempotency_key uuid,
  p_category text,
  p_subject text,
  p_details text,
  p_form_data jsonb default '{}'::jsonb
)
returns table (
  request_id uuid,
  request_number text,
  request_status text,
  request_created_at timestamptz,
  idempotent_replay boolean
)
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $create_request$
declare
  v_user_id uuid := auth.uid();
  v_existing_request_id uuid;
  v_existing_fingerprint text;
  v_fingerprint text;
  v_request_id uuid;
  v_request_number text;
  v_status text;
  v_created_at timestamptz;
  v_inserted integer;
  v_count integer;
  v_window_started_at timestamptz;
begin
  if v_user_id is null then
    raise exception using errcode = '42501', message = 'unauthorized';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'idempotency_key_required';
  end if;

  -- Validate before claiming the idempotency key.
  if p_category is null or p_category not in (
    'complaint', 'service_request', 'order_enquiry', 'itr_support',
    'sip_registration', 'sip_start', 'sip_pause', 'sip_date_change',
    'sip_topup', 'sip_enquiry'
  ) then
    raise exception using errcode = '22023', message = 'invalid_category';
  end if;
  if p_subject is null or char_length(trim(p_subject)) not between 1 and 160
     or p_details is null or char_length(trim(p_details)) not between 1 and 5000 then
    raise exception using errcode = '22023', message = 'invalid_request_text';
  end if;
  if p_form_data is null or jsonb_typeof(p_form_data) <> 'object'
     or pg_column_size(p_form_data) > 8192 then
    raise exception using errcode = '22023', message = 'invalid_form_data';
  end if;

  v_fingerprint := md5(jsonb_build_object(
    'category', p_category,
    'subject', trim(p_subject),
    'details', trim(p_details),
    'form_data', p_form_data
  )::text);

  insert into private.customer_request_idempotency
    (customer_user_id, idempotency_key, payload_fingerprint, request_id)
  values (v_user_id, p_idempotency_key, v_fingerprint, null)
  on conflict (customer_user_id, idempotency_key) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    select i.request_id, i.payload_fingerprint
    into v_existing_request_id, v_existing_fingerprint
    from private.customer_request_idempotency i
    where i.customer_user_id = v_user_id
      and i.idempotency_key = p_idempotency_key;

    if v_existing_fingerprint is distinct from v_fingerprint then
      raise exception using errcode = '22023', message = 'idempotency_key_payload_mismatch';
    end if;
    if v_existing_request_id is null then
      raise exception using errcode = '40001', message = 'request_in_progress_retry';
    end if;

    return query
    select cr.id, cr.request_number, cr.status, cr.created_at, true
    from public.customer_requests cr
    where cr.id = v_existing_request_id
      and cr.customer_user_id = v_user_id;
    return;
  end if;

  -- Serialize rate accounting for this user to avoid concurrent bypass.
  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));

  insert into private.customer_request_rate_limits
    (customer_user_id, window_started_at, request_count)
  values (v_user_id, now(), 1)
  on conflict (customer_user_id) do update
  set window_started_at = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then now()
        else private.customer_request_rate_limits.window_started_at
      end,
      request_count = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then 1
        else private.customer_request_rate_limits.request_count + 1
      end
  returning request_count, window_started_at
  into v_count, v_window_started_at;

  if v_count > 5 then
    raise exception using errcode = 'P0001', message = 'rate_limited';
  end if;

  insert into public.customer_requests
    (customer_user_id, category, subject, details, form_data)
  values
    (v_user_id, p_category, trim(p_subject), trim(p_details), p_form_data)
  returning id, customer_requests.request_number, customer_requests.status, customer_requests.created_at
  into v_request_id, v_request_number, v_status, v_created_at;

  update private.customer_request_idempotency
  set request_id = v_request_id
  where customer_user_id = v_user_id
    and idempotency_key = p_idempotency_key;

  return query select v_request_id, v_request_number, v_status, v_created_at, false;
end;
$create_request$;
revoke all on function public.create_customer_request(uuid, text, text, text, jsonb) from public, anon;
grant execute on function public.create_customer_request(uuid, text, text, text, jsonb) to authenticated;

-- Customer-safe status history: own request only; no actor IDs or private notes.
create or replace function public.get_my_customer_request_status_history(p_request_id uuid)
returns table (event_type text, new_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $history$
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
$history$;
revoke all on function public.get_my_customer_request_status_history(uuid) from public, anon;
grant execute on function public.get_my_customer_request_status_history(uuid) to authenticated;

drop trigger if exists customer_requests_touch_updated_at on public.customer_requests;
create trigger customer_requests_touch_updated_at
before update on public.customer_requests
for each row execute function private.touch_customer_request_updated_at();

drop trigger if exists customer_requests_log_event on public.customer_requests;
create trigger customer_requests_log_event
after insert or update of status on public.customer_requests
for each row execute function private.log_customer_request_event();

drop trigger if exists customer_requests_validate_form_data on public.customer_requests;
create trigger customer_requests_validate_form_data
before insert or update of category, form_data on public.customer_requests
for each row execute function private.validate_customer_request_form_data();

alter table public.customer_requests enable row level security;
alter table private.admin_users enable row level security;
alter table private.customer_request_events enable row level security;
alter table private.customer_request_admin_notes enable row level security;

revoke all on public.customer_requests from public, anon, authenticated;
grant select on public.customer_requests to authenticated;
-- Customer inserts are only allowed through public.create_customer_request().

drop policy if exists customer_requests_read_own_or_admin on public.customer_requests;
create policy customer_requests_read_own_or_admin
on public.customer_requests for select to authenticated
using (customer_user_id = auth.uid() or private.is_active_admin());

drop policy if exists customer_requests_insert_own on public.customer_requests;
-- No direct INSERT policy: the authenticated customer uses the validated RPC.

-- No direct UPDATE grant or policy. Status updates must use the audited RPC.
drop policy if exists customer_requests_admin_update on public.customer_requests;

-- Private tables have no client-role table grants. Admin Edge Functions must
-- verify active membership first and use server-side credentials for admin reads.
revoke all on private.admin_users from public, anon, authenticated;
revoke all on private.customer_request_events from public, anon, authenticated;
revoke all on private.customer_request_admin_notes from public, anon, authenticated;
revoke all on private.customer_request_idempotency from public, anon, authenticated;
revoke all on private.customer_request_rate_limits from public, anon, authenticated;

commit;

-- Trusted operator bootstrap is a separate, manually reviewed operation:
-- INSERT INTO private.admin_users (user_id, active, created_by)
-- VALUES ('<ADMIN_AUTH_USER_UUID>', true, '<TRUSTED_OPERATOR_AUTH_UUID>');
--
-- Remaining separate controls: admin note RPC/Edge Function, retention,
-- notification delivery, and abuse monitoring. The create RPC enforces a basic
-- per-user database rate limit; edge/WAF abuse controls are still recommended.
 then
    raise exception using errcode = '22023', message = 'invalid_sip_date';
  end if;

  if new.category in ('sip_start','sip_pause','sip_date_change','sip_topup')
     and coalesce(new.form_data ->> case new.category
       when 'sip_start' then 'sipStartMonth'
       when 'sip_pause' then 'sipPauseMonth'
       else 'sipEffectiveMonth' end, '') !~ '^[0-9]{4}-(0[1-9]|1[0-2])  loop
    if not (item.key = any(allowed_keys)) then
      raise exception using errcode = '22023', message = 'invalid_form_field';
    end if;

    if jsonb_typeof(item.value) not in ('string', 'number') then
      raise exception using errcode = '22023', message = 'invalid_form_value';
    end if;

    value_text := trim(both '"' from item.value::text);
    if char_length(value_text) > 160 then
      raise exception using errcode = '22023', message = 'form_value_too_long';
    end if;

    if item.key = 'sipLastFour' and value_text !~ '^[0-9]{4}$' then
      raise exception using errcode = '22023', message = 'invalid_folio_suffix';
    end if;

    if value_text ~* '(^|[^A-Z0-9])[A-Z]{5}[0-9]{4}[A-Z]([^A-Z0-9]|$)'
       or value_text ~ '(^|[^0-9])[0-9]{12}([^0-9]|$)'
       or value_text ~* '(otp|password|aadhaar|pan card|bank account|ifsc)' then
      raise exception using errcode = '22023', message = 'sensitive_data_not_allowed';
    end if;
  end loop;

  return new;
end;
$validate$;
revoke all on function private.validate_customer_request_form_data() from public, anon, authenticated;

-- Admin-only status transition. The update and audit trigger share one transaction.
create or replace function public.admin_transition_customer_request(
  p_request_id uuid,
  p_new_status text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $transition$
declare
  v_old_status text;
begin
  if auth.uid() is null or not private.is_active_admin() then
    raise exception using errcode = '42501', message = 'forbidden';
  end if;

  if p_new_status is null or p_new_status not in
    ('submitted', 'in_review', 'waiting_for_customer', 'resolved', 'closed') then
    raise exception using errcode = '22023', message = 'invalid_status';
  end if;

  select status into v_old_status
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
$transition$;
revoke all on function public.admin_transition_customer_request(uuid, text) from public, anon;
grant execute on function public.admin_transition_customer_request(uuid, text) to authenticated;

-- Atomic customer request creation with durable idempotency and a database rate limit.
-- One fixed 10-minute window per customer; maximum 5 new requests per window.
create or replace function public.create_customer_request(
  p_idempotency_key uuid,
  p_category text,
  p_subject text,
  p_details text,
  p_form_data jsonb default '{}'::jsonb
)
returns table (
  request_id uuid,
  request_number text,
  request_status text,
  request_created_at timestamptz,
  idempotent_replay boolean
)
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $create_request$
declare
  v_user_id uuid := auth.uid();
  v_existing_request_id uuid;
  v_existing_fingerprint text;
  v_fingerprint text;
  v_request_id uuid;
  v_request_number text;
  v_status text;
  v_created_at timestamptz;
  v_inserted integer;
  v_count integer;
  v_window_started_at timestamptz;
begin
  if v_user_id is null then
    raise exception using errcode = '42501', message = 'unauthorized';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'idempotency_key_required';
  end if;

  -- Validate before claiming the idempotency key.
  if p_category is null or p_category not in (
    'complaint', 'service_request', 'order_enquiry', 'itr_support',
    'sip_registration', 'sip_start', 'sip_pause', 'sip_date_change',
    'sip_topup', 'sip_enquiry'
  ) then
    raise exception using errcode = '22023', message = 'invalid_category';
  end if;
  if p_subject is null or char_length(trim(p_subject)) not between 1 and 160
     or p_details is null or char_length(trim(p_details)) not between 1 and 5000 then
    raise exception using errcode = '22023', message = 'invalid_request_text';
  end if;
  if p_form_data is null or jsonb_typeof(p_form_data) <> 'object'
     or pg_column_size(p_form_data) > 8192 then
    raise exception using errcode = '22023', message = 'invalid_form_data';
  end if;

  v_fingerprint := md5(jsonb_build_object(
    'category', p_category,
    'subject', trim(p_subject),
    'details', trim(p_details),
    'form_data', p_form_data
  )::text);

  insert into private.customer_request_idempotency
    (customer_user_id, idempotency_key, payload_fingerprint, request_id)
  values (v_user_id, p_idempotency_key, v_fingerprint, null)
  on conflict (customer_user_id, idempotency_key) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    select i.request_id, i.payload_fingerprint
    into v_existing_request_id, v_existing_fingerprint
    from private.customer_request_idempotency i
    where i.customer_user_id = v_user_id
      and i.idempotency_key = p_idempotency_key;

    if v_existing_fingerprint is distinct from v_fingerprint then
      raise exception using errcode = '22023', message = 'idempotency_key_payload_mismatch';
    end if;
    if v_existing_request_id is null then
      raise exception using errcode = '40001', message = 'request_in_progress_retry';
    end if;

    return query
    select cr.id, cr.request_number, cr.status, cr.created_at, true
    from public.customer_requests cr
    where cr.id = v_existing_request_id
      and cr.customer_user_id = v_user_id;
    return;
  end if;

  -- Serialize rate accounting for this user to avoid concurrent bypass.
  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));

  insert into private.customer_request_rate_limits
    (customer_user_id, window_started_at, request_count)
  values (v_user_id, now(), 1)
  on conflict (customer_user_id) do update
  set window_started_at = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then now()
        else private.customer_request_rate_limits.window_started_at
      end,
      request_count = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then 1
        else private.customer_request_rate_limits.request_count + 1
      end
  returning request_count, window_started_at
  into v_count, v_window_started_at;

  if v_count > 5 then
    raise exception using errcode = 'P0001', message = 'rate_limited';
  end if;

  insert into public.customer_requests
    (customer_user_id, category, subject, details, form_data)
  values
    (v_user_id, p_category, trim(p_subject), trim(p_details), p_form_data)
  returning id, customer_requests.request_number, customer_requests.status, customer_requests.created_at
  into v_request_id, v_request_number, v_status, v_created_at;

  update private.customer_request_idempotency
  set request_id = v_request_id
  where customer_user_id = v_user_id
    and idempotency_key = p_idempotency_key;

  return query select v_request_id, v_request_number, v_status, v_created_at, false;
end;
$create_request$;
revoke all on function public.create_customer_request(uuid, text, text, text, jsonb) from public, anon;
grant execute on function public.create_customer_request(uuid, text, text, text, jsonb) to authenticated;

-- Customer-safe status history: own request only; no actor IDs or private notes.
create or replace function public.get_my_customer_request_status_history(p_request_id uuid)
returns table (event_type text, new_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $history$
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
$history$;
revoke all on function public.get_my_customer_request_status_history(uuid) from public, anon;
grant execute on function public.get_my_customer_request_status_history(uuid) to authenticated;

drop trigger if exists customer_requests_touch_updated_at on public.customer_requests;
create trigger customer_requests_touch_updated_at
before update on public.customer_requests
for each row execute function private.touch_customer_request_updated_at();

drop trigger if exists customer_requests_log_event on public.customer_requests;
create trigger customer_requests_log_event
after insert or update of status on public.customer_requests
for each row execute function private.log_customer_request_event();

drop trigger if exists customer_requests_validate_form_data on public.customer_requests;
create trigger customer_requests_validate_form_data
before insert or update of category, form_data on public.customer_requests
for each row execute function private.validate_customer_request_form_data();

alter table public.customer_requests enable row level security;
alter table private.admin_users enable row level security;
alter table private.customer_request_events enable row level security;
alter table private.customer_request_admin_notes enable row level security;

revoke all on public.customer_requests from public, anon, authenticated;
grant select on public.customer_requests to authenticated;
-- Customer inserts are only allowed through public.create_customer_request().

drop policy if exists customer_requests_read_own_or_admin on public.customer_requests;
create policy customer_requests_read_own_or_admin
on public.customer_requests for select to authenticated
using (customer_user_id = auth.uid() or private.is_active_admin());

drop policy if exists customer_requests_insert_own on public.customer_requests;
-- No direct INSERT policy: the authenticated customer uses the validated RPC.

-- No direct UPDATE grant or policy. Status updates must use the audited RPC.
drop policy if exists customer_requests_admin_update on public.customer_requests;

-- Private tables have no client-role table grants. Admin Edge Functions must
-- verify active membership first and use server-side credentials for admin reads.
revoke all on private.admin_users from public, anon, authenticated;
revoke all on private.customer_request_events from public, anon, authenticated;
revoke all on private.customer_request_admin_notes from public, anon, authenticated;
revoke all on private.customer_request_idempotency from public, anon, authenticated;
revoke all on private.customer_request_rate_limits from public, anon, authenticated;

commit;

-- Trusted operator bootstrap is a separate, manually reviewed operation:
-- INSERT INTO private.admin_users (user_id, active, created_by)
-- VALUES ('<ADMIN_AUTH_USER_UUID>', true, '<TRUSTED_OPERATOR_AUTH_UUID>');
--
-- Remaining separate controls: admin note RPC/Edge Function, retention,
-- notification delivery, and abuse monitoring. The create RPC enforces a basic
-- per-user database rate limit; edge/WAF abuse controls are still recommended.
 then
    raise exception using errcode = '22023', message = 'invalid_effective_month';
  end if;

  if new.category = 'sip_date_change' and (
    coalesce(new.form_data ->> 'sipCurrentDate', '') !~ '^([1-9]|1[0-9]|2[0-8])  loop
    if not (item.key = any(allowed_keys)) then
      raise exception using errcode = '22023', message = 'invalid_form_field';
    end if;

    if jsonb_typeof(item.value) not in ('string', 'number') then
      raise exception using errcode = '22023', message = 'invalid_form_value';
    end if;

    value_text := trim(both '"' from item.value::text);
    if char_length(value_text) > 160 then
      raise exception using errcode = '22023', message = 'form_value_too_long';
    end if;

    if item.key = 'sipLastFour' and value_text !~ '^[0-9]{4}$' then
      raise exception using errcode = '22023', message = 'invalid_folio_suffix';
    end if;

    if value_text ~* '(^|[^A-Z0-9])[A-Z]{5}[0-9]{4}[A-Z]([^A-Z0-9]|$)'
       or value_text ~ '(^|[^0-9])[0-9]{12}([^0-9]|$)'
       or value_text ~* '(otp|password|aadhaar|pan card|bank account|ifsc)' then
      raise exception using errcode = '22023', message = 'sensitive_data_not_allowed';
    end if;
  end loop;

  return new;
end;
$validate$;
revoke all on function private.validate_customer_request_form_data() from public, anon, authenticated;

-- Admin-only status transition. The update and audit trigger share one transaction.
create or replace function public.admin_transition_customer_request(
  p_request_id uuid,
  p_new_status text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $transition$
declare
  v_old_status text;
begin
  if auth.uid() is null or not private.is_active_admin() then
    raise exception using errcode = '42501', message = 'forbidden';
  end if;

  if p_new_status is null or p_new_status not in
    ('submitted', 'in_review', 'waiting_for_customer', 'resolved', 'closed') then
    raise exception using errcode = '22023', message = 'invalid_status';
  end if;

  select status into v_old_status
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
$transition$;
revoke all on function public.admin_transition_customer_request(uuid, text) from public, anon;
grant execute on function public.admin_transition_customer_request(uuid, text) to authenticated;

-- Atomic customer request creation with durable idempotency and a database rate limit.
-- One fixed 10-minute window per customer; maximum 5 new requests per window.
create or replace function public.create_customer_request(
  p_idempotency_key uuid,
  p_category text,
  p_subject text,
  p_details text,
  p_form_data jsonb default '{}'::jsonb
)
returns table (
  request_id uuid,
  request_number text,
  request_status text,
  request_created_at timestamptz,
  idempotent_replay boolean
)
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $create_request$
declare
  v_user_id uuid := auth.uid();
  v_existing_request_id uuid;
  v_existing_fingerprint text;
  v_fingerprint text;
  v_request_id uuid;
  v_request_number text;
  v_status text;
  v_created_at timestamptz;
  v_inserted integer;
  v_count integer;
  v_window_started_at timestamptz;
begin
  if v_user_id is null then
    raise exception using errcode = '42501', message = 'unauthorized';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'idempotency_key_required';
  end if;

  -- Validate before claiming the idempotency key.
  if p_category is null or p_category not in (
    'complaint', 'service_request', 'order_enquiry', 'itr_support',
    'sip_registration', 'sip_start', 'sip_pause', 'sip_date_change',
    'sip_topup', 'sip_enquiry'
  ) then
    raise exception using errcode = '22023', message = 'invalid_category';
  end if;
  if p_subject is null or char_length(trim(p_subject)) not between 1 and 160
     or p_details is null or char_length(trim(p_details)) not between 1 and 5000 then
    raise exception using errcode = '22023', message = 'invalid_request_text';
  end if;
  if p_form_data is null or jsonb_typeof(p_form_data) <> 'object'
     or pg_column_size(p_form_data) > 8192 then
    raise exception using errcode = '22023', message = 'invalid_form_data';
  end if;

  v_fingerprint := md5(jsonb_build_object(
    'category', p_category,
    'subject', trim(p_subject),
    'details', trim(p_details),
    'form_data', p_form_data
  )::text);

  insert into private.customer_request_idempotency
    (customer_user_id, idempotency_key, payload_fingerprint, request_id)
  values (v_user_id, p_idempotency_key, v_fingerprint, null)
  on conflict (customer_user_id, idempotency_key) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    select i.request_id, i.payload_fingerprint
    into v_existing_request_id, v_existing_fingerprint
    from private.customer_request_idempotency i
    where i.customer_user_id = v_user_id
      and i.idempotency_key = p_idempotency_key;

    if v_existing_fingerprint is distinct from v_fingerprint then
      raise exception using errcode = '22023', message = 'idempotency_key_payload_mismatch';
    end if;
    if v_existing_request_id is null then
      raise exception using errcode = '40001', message = 'request_in_progress_retry';
    end if;

    return query
    select cr.id, cr.request_number, cr.status, cr.created_at, true
    from public.customer_requests cr
    where cr.id = v_existing_request_id
      and cr.customer_user_id = v_user_id;
    return;
  end if;

  -- Serialize rate accounting for this user to avoid concurrent bypass.
  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));

  insert into private.customer_request_rate_limits
    (customer_user_id, window_started_at, request_count)
  values (v_user_id, now(), 1)
  on conflict (customer_user_id) do update
  set window_started_at = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then now()
        else private.customer_request_rate_limits.window_started_at
      end,
      request_count = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then 1
        else private.customer_request_rate_limits.request_count + 1
      end
  returning request_count, window_started_at
  into v_count, v_window_started_at;

  if v_count > 5 then
    raise exception using errcode = 'P0001', message = 'rate_limited';
  end if;

  insert into public.customer_requests
    (customer_user_id, category, subject, details, form_data)
  values
    (v_user_id, p_category, trim(p_subject), trim(p_details), p_form_data)
  returning id, customer_requests.request_number, customer_requests.status, customer_requests.created_at
  into v_request_id, v_request_number, v_status, v_created_at;

  update private.customer_request_idempotency
  set request_id = v_request_id
  where customer_user_id = v_user_id
    and idempotency_key = p_idempotency_key;

  return query select v_request_id, v_request_number, v_status, v_created_at, false;
end;
$create_request$;
revoke all on function public.create_customer_request(uuid, text, text, text, jsonb) from public, anon;
grant execute on function public.create_customer_request(uuid, text, text, text, jsonb) to authenticated;

-- Customer-safe status history: own request only; no actor IDs or private notes.
create or replace function public.get_my_customer_request_status_history(p_request_id uuid)
returns table (event_type text, new_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $history$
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
$history$;
revoke all on function public.get_my_customer_request_status_history(uuid) from public, anon;
grant execute on function public.get_my_customer_request_status_history(uuid) to authenticated;

drop trigger if exists customer_requests_touch_updated_at on public.customer_requests;
create trigger customer_requests_touch_updated_at
before update on public.customer_requests
for each row execute function private.touch_customer_request_updated_at();

drop trigger if exists customer_requests_log_event on public.customer_requests;
create trigger customer_requests_log_event
after insert or update of status on public.customer_requests
for each row execute function private.log_customer_request_event();

drop trigger if exists customer_requests_validate_form_data on public.customer_requests;
create trigger customer_requests_validate_form_data
before insert or update of category, form_data on public.customer_requests
for each row execute function private.validate_customer_request_form_data();

alter table public.customer_requests enable row level security;
alter table private.admin_users enable row level security;
alter table private.customer_request_events enable row level security;
alter table private.customer_request_admin_notes enable row level security;

revoke all on public.customer_requests from public, anon, authenticated;
grant select on public.customer_requests to authenticated;
-- Customer inserts are only allowed through public.create_customer_request().

drop policy if exists customer_requests_read_own_or_admin on public.customer_requests;
create policy customer_requests_read_own_or_admin
on public.customer_requests for select to authenticated
using (customer_user_id = auth.uid() or private.is_active_admin());

drop policy if exists customer_requests_insert_own on public.customer_requests;
-- No direct INSERT policy: the authenticated customer uses the validated RPC.

-- No direct UPDATE grant or policy. Status updates must use the audited RPC.
drop policy if exists customer_requests_admin_update on public.customer_requests;

-- Private tables have no client-role table grants. Admin Edge Functions must
-- verify active membership first and use server-side credentials for admin reads.
revoke all on private.admin_users from public, anon, authenticated;
revoke all on private.customer_request_events from public, anon, authenticated;
revoke all on private.customer_request_admin_notes from public, anon, authenticated;
revoke all on private.customer_request_idempotency from public, anon, authenticated;
revoke all on private.customer_request_rate_limits from public, anon, authenticated;

commit;

-- Trusted operator bootstrap is a separate, manually reviewed operation:
-- INSERT INTO private.admin_users (user_id, active, created_by)
-- VALUES ('<ADMIN_AUTH_USER_UUID>', true, '<TRUSTED_OPERATOR_AUTH_UUID>');
--
-- Remaining separate controls: admin note RPC/Edge Function, retention,
-- notification delivery, and abuse monitoring. The create RPC enforces a basic
-- per-user database rate limit; edge/WAF abuse controls are still recommended.

    or coalesce(new.form_data ->> 'sipNewDate', '') !~ '^([1-9]|1[0-9]|2[0-8])  loop
    if not (item.key = any(allowed_keys)) then
      raise exception using errcode = '22023', message = 'invalid_form_field';
    end if;

    if jsonb_typeof(item.value) not in ('string', 'number') then
      raise exception using errcode = '22023', message = 'invalid_form_value';
    end if;

    value_text := trim(both '"' from item.value::text);
    if char_length(value_text) > 160 then
      raise exception using errcode = '22023', message = 'form_value_too_long';
    end if;

    if item.key = 'sipLastFour' and value_text !~ '^[0-9]{4}$' then
      raise exception using errcode = '22023', message = 'invalid_folio_suffix';
    end if;

    if value_text ~* '(^|[^A-Z0-9])[A-Z]{5}[0-9]{4}[A-Z]([^A-Z0-9]|$)'
       or value_text ~ '(^|[^0-9])[0-9]{12}([^0-9]|$)'
       or value_text ~* '(otp|password|aadhaar|pan card|bank account|ifsc)' then
      raise exception using errcode = '22023', message = 'sensitive_data_not_allowed';
    end if;
  end loop;

  return new;
end;
$validate$;
revoke all on function private.validate_customer_request_form_data() from public, anon, authenticated;

-- Admin-only status transition. The update and audit trigger share one transaction.
create or replace function public.admin_transition_customer_request(
  p_request_id uuid,
  p_new_status text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $transition$
declare
  v_old_status text;
begin
  if auth.uid() is null or not private.is_active_admin() then
    raise exception using errcode = '42501', message = 'forbidden';
  end if;

  if p_new_status is null or p_new_status not in
    ('submitted', 'in_review', 'waiting_for_customer', 'resolved', 'closed') then
    raise exception using errcode = '22023', message = 'invalid_status';
  end if;

  select status into v_old_status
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
$transition$;
revoke all on function public.admin_transition_customer_request(uuid, text) from public, anon;
grant execute on function public.admin_transition_customer_request(uuid, text) to authenticated;

-- Atomic customer request creation with durable idempotency and a database rate limit.
-- One fixed 10-minute window per customer; maximum 5 new requests per window.
create or replace function public.create_customer_request(
  p_idempotency_key uuid,
  p_category text,
  p_subject text,
  p_details text,
  p_form_data jsonb default '{}'::jsonb
)
returns table (
  request_id uuid,
  request_number text,
  request_status text,
  request_created_at timestamptz,
  idempotent_replay boolean
)
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $create_request$
declare
  v_user_id uuid := auth.uid();
  v_existing_request_id uuid;
  v_existing_fingerprint text;
  v_fingerprint text;
  v_request_id uuid;
  v_request_number text;
  v_status text;
  v_created_at timestamptz;
  v_inserted integer;
  v_count integer;
  v_window_started_at timestamptz;
begin
  if v_user_id is null then
    raise exception using errcode = '42501', message = 'unauthorized';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'idempotency_key_required';
  end if;

  -- Validate before claiming the idempotency key.
  if p_category is null or p_category not in (
    'complaint', 'service_request', 'order_enquiry', 'itr_support',
    'sip_registration', 'sip_start', 'sip_pause', 'sip_date_change',
    'sip_topup', 'sip_enquiry'
  ) then
    raise exception using errcode = '22023', message = 'invalid_category';
  end if;
  if p_subject is null or char_length(trim(p_subject)) not between 1 and 160
     or p_details is null or char_length(trim(p_details)) not between 1 and 5000 then
    raise exception using errcode = '22023', message = 'invalid_request_text';
  end if;
  if p_form_data is null or jsonb_typeof(p_form_data) <> 'object'
     or pg_column_size(p_form_data) > 8192 then
    raise exception using errcode = '22023', message = 'invalid_form_data';
  end if;

  v_fingerprint := md5(jsonb_build_object(
    'category', p_category,
    'subject', trim(p_subject),
    'details', trim(p_details),
    'form_data', p_form_data
  )::text);

  insert into private.customer_request_idempotency
    (customer_user_id, idempotency_key, payload_fingerprint, request_id)
  values (v_user_id, p_idempotency_key, v_fingerprint, null)
  on conflict (customer_user_id, idempotency_key) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    select i.request_id, i.payload_fingerprint
    into v_existing_request_id, v_existing_fingerprint
    from private.customer_request_idempotency i
    where i.customer_user_id = v_user_id
      and i.idempotency_key = p_idempotency_key;

    if v_existing_fingerprint is distinct from v_fingerprint then
      raise exception using errcode = '22023', message = 'idempotency_key_payload_mismatch';
    end if;
    if v_existing_request_id is null then
      raise exception using errcode = '40001', message = 'request_in_progress_retry';
    end if;

    return query
    select cr.id, cr.request_number, cr.status, cr.created_at, true
    from public.customer_requests cr
    where cr.id = v_existing_request_id
      and cr.customer_user_id = v_user_id;
    return;
  end if;

  -- Serialize rate accounting for this user to avoid concurrent bypass.
  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));

  insert into private.customer_request_rate_limits
    (customer_user_id, window_started_at, request_count)
  values (v_user_id, now(), 1)
  on conflict (customer_user_id) do update
  set window_started_at = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then now()
        else private.customer_request_rate_limits.window_started_at
      end,
      request_count = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then 1
        else private.customer_request_rate_limits.request_count + 1
      end
  returning request_count, window_started_at
  into v_count, v_window_started_at;

  if v_count > 5 then
    raise exception using errcode = 'P0001', message = 'rate_limited';
  end if;

  insert into public.customer_requests
    (customer_user_id, category, subject, details, form_data)
  values
    (v_user_id, p_category, trim(p_subject), trim(p_details), p_form_data)
  returning id, customer_requests.request_number, customer_requests.status, customer_requests.created_at
  into v_request_id, v_request_number, v_status, v_created_at;

  update private.customer_request_idempotency
  set request_id = v_request_id
  where customer_user_id = v_user_id
    and idempotency_key = p_idempotency_key;

  return query select v_request_id, v_request_number, v_status, v_created_at, false;
end;
$create_request$;
revoke all on function public.create_customer_request(uuid, text, text, text, jsonb) from public, anon;
grant execute on function public.create_customer_request(uuid, text, text, text, jsonb) to authenticated;

-- Customer-safe status history: own request only; no actor IDs or private notes.
create or replace function public.get_my_customer_request_status_history(p_request_id uuid)
returns table (event_type text, new_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $history$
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
$history$;
revoke all on function public.get_my_customer_request_status_history(uuid) from public, anon;
grant execute on function public.get_my_customer_request_status_history(uuid) to authenticated;

drop trigger if exists customer_requests_touch_updated_at on public.customer_requests;
create trigger customer_requests_touch_updated_at
before update on public.customer_requests
for each row execute function private.touch_customer_request_updated_at();

drop trigger if exists customer_requests_log_event on public.customer_requests;
create trigger customer_requests_log_event
after insert or update of status on public.customer_requests
for each row execute function private.log_customer_request_event();

drop trigger if exists customer_requests_validate_form_data on public.customer_requests;
create trigger customer_requests_validate_form_data
before insert or update of category, form_data on public.customer_requests
for each row execute function private.validate_customer_request_form_data();

alter table public.customer_requests enable row level security;
alter table private.admin_users enable row level security;
alter table private.customer_request_events enable row level security;
alter table private.customer_request_admin_notes enable row level security;

revoke all on public.customer_requests from public, anon, authenticated;
grant select on public.customer_requests to authenticated;
-- Customer inserts are only allowed through public.create_customer_request().

drop policy if exists customer_requests_read_own_or_admin on public.customer_requests;
create policy customer_requests_read_own_or_admin
on public.customer_requests for select to authenticated
using (customer_user_id = auth.uid() or private.is_active_admin());

drop policy if exists customer_requests_insert_own on public.customer_requests;
-- No direct INSERT policy: the authenticated customer uses the validated RPC.

-- No direct UPDATE grant or policy. Status updates must use the audited RPC.
drop policy if exists customer_requests_admin_update on public.customer_requests;

-- Private tables have no client-role table grants. Admin Edge Functions must
-- verify active membership first and use server-side credentials for admin reads.
revoke all on private.admin_users from public, anon, authenticated;
revoke all on private.customer_request_events from public, anon, authenticated;
revoke all on private.customer_request_admin_notes from public, anon, authenticated;
revoke all on private.customer_request_idempotency from public, anon, authenticated;
revoke all on private.customer_request_rate_limits from public, anon, authenticated;

commit;

-- Trusted operator bootstrap is a separate, manually reviewed operation:
-- INSERT INTO private.admin_users (user_id, active, created_by)
-- VALUES ('<ADMIN_AUTH_USER_UUID>', true, '<TRUSTED_OPERATOR_AUTH_UUID>');
--
-- Remaining separate controls: admin note RPC/Edge Function, retention,
-- notification delivery, and abuse monitoring. The create RPC enforces a basic
-- per-user database rate limit; edge/WAF abuse controls are still recommended.

  ) then
    raise exception using errcode = '22023', message = 'invalid_sip_date';
  end if;

  for item in select key, value from jsonb_each(new.form_data)
  loop
    if not (item.key = any(allowed_keys)) then
      raise exception using errcode = '22023', message = 'invalid_form_field';
    end if;

    if jsonb_typeof(item.value) not in ('string', 'number') then
      raise exception using errcode = '22023', message = 'invalid_form_value';
    end if;

    value_text := trim(both '"' from item.value::text);
    if char_length(value_text) > 160 then
      raise exception using errcode = '22023', message = 'form_value_too_long';
    end if;

    if item.key = 'sipLastFour' and value_text !~ '^[0-9]{4}$' then
      raise exception using errcode = '22023', message = 'invalid_folio_suffix';
    end if;

    if value_text ~* '(^|[^A-Z0-9])[A-Z]{5}[0-9]{4}[A-Z]([^A-Z0-9]|$)'
       or value_text ~ '(^|[^0-9])[0-9]{12}([^0-9]|$)'
       or value_text ~* '(otp|password|aadhaar|pan card|bank account|ifsc)' then
      raise exception using errcode = '22023', message = 'sensitive_data_not_allowed';
    end if;
  end loop;

  return new;
end;
$validate$;
revoke all on function private.validate_customer_request_form_data() from public, anon, authenticated;

-- Admin-only status transition. The update and audit trigger share one transaction.
create or replace function public.admin_transition_customer_request(
  p_request_id uuid,
  p_new_status text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $transition$
declare
  v_old_status text;
begin
  if auth.uid() is null or not private.is_active_admin() then
    raise exception using errcode = '42501', message = 'forbidden';
  end if;

  if p_new_status is null or p_new_status not in
    ('submitted', 'in_review', 'waiting_for_customer', 'resolved', 'closed') then
    raise exception using errcode = '22023', message = 'invalid_status';
  end if;

  select status into v_old_status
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
$transition$;
revoke all on function public.admin_transition_customer_request(uuid, text) from public, anon;
grant execute on function public.admin_transition_customer_request(uuid, text) to authenticated;

-- Atomic customer request creation with durable idempotency and a database rate limit.
-- One fixed 10-minute window per customer; maximum 5 new requests per window.
create or replace function public.create_customer_request(
  p_idempotency_key uuid,
  p_category text,
  p_subject text,
  p_details text,
  p_form_data jsonb default '{}'::jsonb
)
returns table (
  request_id uuid,
  request_number text,
  request_status text,
  request_created_at timestamptz,
  idempotent_replay boolean
)
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $create_request$
declare
  v_user_id uuid := auth.uid();
  v_existing_request_id uuid;
  v_existing_fingerprint text;
  v_fingerprint text;
  v_request_id uuid;
  v_request_number text;
  v_status text;
  v_created_at timestamptz;
  v_inserted integer;
  v_count integer;
  v_window_started_at timestamptz;
begin
  if v_user_id is null then
    raise exception using errcode = '42501', message = 'unauthorized';
  end if;

  if p_idempotency_key is null then
    raise exception using errcode = '22023', message = 'idempotency_key_required';
  end if;

  -- Validate before claiming the idempotency key.
  if p_category is null or p_category not in (
    'complaint', 'service_request', 'order_enquiry', 'itr_support',
    'sip_registration', 'sip_start', 'sip_pause', 'sip_date_change',
    'sip_topup', 'sip_enquiry'
  ) then
    raise exception using errcode = '22023', message = 'invalid_category';
  end if;
  if p_subject is null or char_length(trim(p_subject)) not between 1 and 160
     or p_details is null or char_length(trim(p_details)) not between 1 and 5000 then
    raise exception using errcode = '22023', message = 'invalid_request_text';
  end if;
  if p_form_data is null or jsonb_typeof(p_form_data) <> 'object'
     or pg_column_size(p_form_data) > 8192 then
    raise exception using errcode = '22023', message = 'invalid_form_data';
  end if;

  v_fingerprint := md5(jsonb_build_object(
    'category', p_category,
    'subject', trim(p_subject),
    'details', trim(p_details),
    'form_data', p_form_data
  )::text);

  insert into private.customer_request_idempotency
    (customer_user_id, idempotency_key, payload_fingerprint, request_id)
  values (v_user_id, p_idempotency_key, v_fingerprint, null)
  on conflict (customer_user_id, idempotency_key) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    select i.request_id, i.payload_fingerprint
    into v_existing_request_id, v_existing_fingerprint
    from private.customer_request_idempotency i
    where i.customer_user_id = v_user_id
      and i.idempotency_key = p_idempotency_key;

    if v_existing_fingerprint is distinct from v_fingerprint then
      raise exception using errcode = '22023', message = 'idempotency_key_payload_mismatch';
    end if;
    if v_existing_request_id is null then
      raise exception using errcode = '40001', message = 'request_in_progress_retry';
    end if;

    return query
    select cr.id, cr.request_number, cr.status, cr.created_at, true
    from public.customer_requests cr
    where cr.id = v_existing_request_id
      and cr.customer_user_id = v_user_id;
    return;
  end if;

  -- Serialize rate accounting for this user to avoid concurrent bypass.
  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));

  insert into private.customer_request_rate_limits
    (customer_user_id, window_started_at, request_count)
  values (v_user_id, now(), 1)
  on conflict (customer_user_id) do update
  set window_started_at = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then now()
        else private.customer_request_rate_limits.window_started_at
      end,
      request_count = case
        when private.customer_request_rate_limits.window_started_at <= now() - interval '10 minutes'
          then 1
        else private.customer_request_rate_limits.request_count + 1
      end
  returning request_count, window_started_at
  into v_count, v_window_started_at;

  if v_count > 5 then
    raise exception using errcode = 'P0001', message = 'rate_limited';
  end if;

  insert into public.customer_requests
    (customer_user_id, category, subject, details, form_data)
  values
    (v_user_id, p_category, trim(p_subject), trim(p_details), p_form_data)
  returning id, customer_requests.request_number, customer_requests.status, customer_requests.created_at
  into v_request_id, v_request_number, v_status, v_created_at;

  update private.customer_request_idempotency
  set request_id = v_request_id
  where customer_user_id = v_user_id
    and idempotency_key = p_idempotency_key;

  return query select v_request_id, v_request_number, v_status, v_created_at, false;
end;
$create_request$;
revoke all on function public.create_customer_request(uuid, text, text, text, jsonb) from public, anon;
grant execute on function public.create_customer_request(uuid, text, text, text, jsonb) to authenticated;

-- Customer-safe status history: own request only; no actor IDs or private notes.
create or replace function public.get_my_customer_request_status_history(p_request_id uuid)
returns table (event_type text, new_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $history$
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
$history$;
revoke all on function public.get_my_customer_request_status_history(uuid) from public, anon;
grant execute on function public.get_my_customer_request_status_history(uuid) to authenticated;

drop trigger if exists customer_requests_touch_updated_at on public.customer_requests;
create trigger customer_requests_touch_updated_at
before update on public.customer_requests
for each row execute function private.touch_customer_request_updated_at();

drop trigger if exists customer_requests_log_event on public.customer_requests;
create trigger customer_requests_log_event
after insert or update of status on public.customer_requests
for each row execute function private.log_customer_request_event();

drop trigger if exists customer_requests_validate_form_data on public.customer_requests;
create trigger customer_requests_validate_form_data
before insert or update of category, form_data on public.customer_requests
for each row execute function private.validate_customer_request_form_data();

alter table public.customer_requests enable row level security;
alter table private.admin_users enable row level security;
alter table private.customer_request_events enable row level security;
alter table private.customer_request_admin_notes enable row level security;

revoke all on public.customer_requests from public, anon, authenticated;
grant select on public.customer_requests to authenticated;
-- Customer inserts are only allowed through public.create_customer_request().

drop policy if exists customer_requests_read_own_or_admin on public.customer_requests;
create policy customer_requests_read_own_or_admin
on public.customer_requests for select to authenticated
using (customer_user_id = auth.uid() or private.is_active_admin());

drop policy if exists customer_requests_insert_own on public.customer_requests;
-- No direct INSERT policy: the authenticated customer uses the validated RPC.

-- No direct UPDATE grant or policy. Status updates must use the audited RPC.
drop policy if exists customer_requests_admin_update on public.customer_requests;

-- Private tables have no client-role table grants. Admin Edge Functions must
-- verify active membership first and use server-side credentials for admin reads.
revoke all on private.admin_users from public, anon, authenticated;
revoke all on private.customer_request_events from public, anon, authenticated;
revoke all on private.customer_request_admin_notes from public, anon, authenticated;
revoke all on private.customer_request_idempotency from public, anon, authenticated;
revoke all on private.customer_request_rate_limits from public, anon, authenticated;

commit;

-- Trusted operator bootstrap is a separate, manually reviewed operation:
-- INSERT INTO private.admin_users (user_id, active, created_by)
-- VALUES ('<ADMIN_AUTH_USER_UUID>', true, '<TRUSTED_OPERATOR_AUTH_UUID>');
--
-- Remaining separate controls: admin note RPC/Edge Function, retention,
-- notification delivery, and abuse monitoring. The create RPC enforces a basic
-- per-user database rate limit; edge/WAF abuse controls are still recommended.
