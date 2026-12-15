-- FINEDUCATION INSTITUTE — forward recovery migration

-- Reconstructed from the retained Supabase migration ledger on 2026-12-15.

-- IMPORTANT: this file is prepared for review only and has NOT been applied.

-- Apply only after confirming this project is the intended website backend and

-- a database backup plus a separate avatars Storage object backup are verified.

-- The destructive migration remove_7_phase_fineducation_features_restore_legacy_app

-- is intentionally excluded. No DROP TABLE, DROP SCHEMA, DELETE or TRUNCATE is included.



-- Original migration 20261214053831: phase_1_profiles_auth_storage
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  mobile text not null default '',
  photo_path text,
  pan_masked text,
  consent_at timestamptz,
  consent_version text,
  role text not null default 'user' check (role in ('user','admin')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists private.profile_identity (
  user_id uuid primary key references auth.users(id) on delete cascade,
  pan_ciphertext bytea not null,
  encryption_version smallint not null default 1,
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table private.profile_identity enable row level security;

revoke all on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;
grant update (full_name, mobile, photo_path, updated_at) on public.profiles to authenticated;

drop policy if exists "Users can read their own profile" on public.profiles;
create policy "Users can read their own profile"
  on public.profiles for select to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "Users can update their own profile" on public.profiles;
create policy "Users can update their own profile"
  on public.profiles for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

revoke all on private.profile_identity from public, anon, authenticated;
grant all on private.profile_identity to service_role;

create or replace function private.create_profile_for_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (
    user_id, full_name, consent_at, consent_version
  )
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    case when new.raw_user_meta_data ->> 'consent_accepted' = 'true' then now() else null end,
    case when new.raw_user_meta_data ->> 'consent_accepted' = 'true'
      then coalesce(new.raw_user_meta_data ->> 'consent_version', 'v1') else null end
  )
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
  after insert on auth.users
  for each row execute function private.create_profile_for_new_user();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 307200, array['image/jpeg'])
on conflict (id) do nothing; -- Preserve existing bucket configuration.

drop policy if exists "Users can view their own avatar" on storage.objects;
create policy "Users can view their own avatar"
  on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "Users can upload their own avatar" on storage.objects;
create policy "Users can upload their own avatar"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "Users can update their own avatar" on storage.objects;
create policy "Users can update their own avatar"
  on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "Users can delete their own avatar" on storage.objects;
create policy "Users can delete their own avatar"
  on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Original migration 20261214053859: phase_1_secure_pan_storage
alter table private.profile_identity set schema public;
revoke all on public.profile_identity from public, anon, authenticated;
grant all on public.profile_identity to service_role;
grant usage on schema public to authenticated;

-- Original migration 20261214054616: phase_1_restrict_existing_rls_event_trigger
revoke all on function public.rls_auto_enable() from public, anon, authenticated;

-- Original migration 20261214055626: phase_1_secure_admin_role_check
create or replace function public.is_current_user_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'admin'
  );
$$;

revoke all on function public.is_current_user_admin() from public;
revoke all on function public.is_current_user_admin() from anon;
grant execute on function public.is_current_user_admin() to authenticated;
grant execute on function public.is_current_user_admin() to service_role;

-- Original migration 20261214055639: phase_1_admin_role_check_invoker_hardening
create or replace function public.is_current_user_admin()
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'admin'
  );
$$;

revoke all on function public.is_current_user_admin() from public;
revoke all on function public.is_current_user_admin() from anon;
grant execute on function public.is_current_user_admin() to authenticated;
grant execute on function public.is_current_user_admin() to service_role;

-- Original migration 20261214060105: phase_2_amfi_fund_data_schema
create table if not exists public.schemes (
  scheme_code text primary key,
  scheme_name text not null,
  amc_name text,
  isin_div_payout text,
  isin_div_reinvestment text,
  plan_type text not null default 'unknown'
    check (plan_type in ('direct','regular','unknown')),
  option_type text not null default 'unknown'
    check (option_type in ('growth','idcw','unknown')),
  scheme_type text,
  scheme_category text,
  is_active boolean not null default true,
  source_updated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.nav_history (
  scheme_code text not null references public.schemes(scheme_code) on delete cascade,
  nav_date date not null,
  nav numeric(20,8) not null check (nav >= 0),
  source text not null default 'AMFI',
  created_at timestamptz not null default now(),
  primary key (scheme_code, nav_date)
);

create table if not exists public.scheme_returns (
  scheme_code text primary key references public.schemes(scheme_code) on delete cascade,
  nav_date date,
  return_1y numeric(12,6),
  return_3y numeric(12,6),
  return_5y numeric(12,6),
  volatility_3y numeric(12,6),
  max_drawdown_3y numeric(12,6),
  calculated_at timestamptz not null default now()
);

create table if not exists public.scheme_meta (
  scheme_code text primary key references public.schemes(scheme_code) on delete cascade,
  category text,
  risk_level text check (risk_level is null or risk_level in ('low','moderate','high','very_high')),
  plan_type text check (plan_type is null or plan_type in ('direct','regular')),
  option_type text check (option_type is null or option_type in ('growth','idcw')),
  notes text,
  updated_at timestamptz not null default now()
);

create index if not exists schemes_category_active_idx
  on public.schemes (scheme_category, is_active, scheme_name);
create index if not exists schemes_name_search_idx
  on public.schemes using gin (to_tsvector('simple', scheme_name));
create index if not exists nav_history_date_idx
  on public.nav_history (nav_date desc);
create index if not exists scheme_returns_sort_1y_idx
  on public.scheme_returns (return_1y desc nulls last);
create index if not exists scheme_returns_sort_3y_idx
  on public.scheme_returns (return_3y desc nulls last);
create index if not exists scheme_returns_sort_5y_idx
  on public.scheme_returns (return_5y desc nulls last);

alter table public.schemes enable row level security;
alter table public.nav_history enable row level security;
alter table public.scheme_returns enable row level security;
alter table public.scheme_meta enable row level security;

revoke all on public.schemes, public.nav_history, public.scheme_returns, public.scheme_meta from public, anon, authenticated;
grant select on public.schemes, public.nav_history, public.scheme_returns, public.scheme_meta to anon, authenticated;
grant all on public.schemes, public.nav_history, public.scheme_returns, public.scheme_meta to service_role;

drop policy if exists "Public can read schemes" on public.schemes;
create policy "Public can read schemes" on public.schemes for select to anon, authenticated using (true);
drop policy if exists "Public can read NAV history" on public.nav_history;
create policy "Public can read NAV history" on public.nav_history for select to anon, authenticated using (true);
drop policy if exists "Public can read scheme returns" on public.scheme_returns;
create policy "Public can read scheme returns" on public.scheme_returns for select to anon, authenticated using (true);
drop policy if exists "Public can read scheme metadata" on public.scheme_meta;
create policy "Public can read scheme metadata" on public.scheme_meta for select to anon, authenticated using (true);

-- Original migration 20261214060312: phase_2_scheme_return_calculation
create or replace function public.refresh_scheme_returns(p_scheme_code text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer := 0;
begin
  with targets as (
    select s.scheme_code
    from public.schemes s
    where p_scheme_code is null or s.scheme_code = p_scheme_code
  ),
  latest as (
    select distinct on (n.scheme_code)
      n.scheme_code, n.nav_date, n.nav
    from public.nav_history n
    join targets t on t.scheme_code = n.scheme_code
    order by n.scheme_code, n.nav_date desc
  ),
  anchors as (
    select
      l.scheme_code, l.nav_date, l.nav,
      (select n.nav from public.nav_history n where n.scheme_code=l.scheme_code and n.nav_date <= (l.nav_date - interval '1 year')::date order by n.nav_date desc limit 1) as nav_1y,
      (select n.nav from public.nav_history n where n.scheme_code=l.scheme_code and n.nav_date <= (l.nav_date - interval '3 years')::date order by n.nav_date desc limit 1) as nav_3y,
      (select n.nav from public.nav_history n where n.scheme_code=l.scheme_code and n.nav_date <= (l.nav_date - interval '5 years')::date order by n.nav_date desc limit 1) as nav_5y
    from latest l
  ),
  daily as (
    select n.scheme_code, n.nav_date, n.nav,
      lag(n.nav) over (partition by n.scheme_code order by n.nav_date) as prev_nav,
      max(n.nav) over (partition by n.scheme_code order by n.nav_date rows between unbounded preceding and current row) as running_peak
    from public.nav_history n
    join latest l on l.scheme_code=n.scheme_code
    where n.nav_date >= (l.nav_date - interval '3 years')::date
  ),
  risk as (
    select scheme_code,
      stddev_samp((nav / nullif(prev_nav,0)) - 1) * sqrt(252::numeric) as volatility_3y,
      min((nav / nullif(running_peak,0)) - 1) as max_drawdown_3y
    from daily
    where prev_nav is not null
    group by scheme_code
  ),
  calculated as (
    select a.scheme_code, a.nav_date,
      case when a.nav_1y > 0 then (power(a.nav / a.nav_1y, 365.25 / greatest(1, a.nav_date - (select min(n.nav_date) from public.nav_history n where n.scheme_code=a.scheme_code and n.nav_date <= (a.nav_date - interval '1 year')::date))) - 1) * 100 end as return_1y,
      case when a.nav_3y > 0 then (power(a.nav / a.nav_3y, 1.0/3.0) - 1) * 100 end as return_3y,
      case when a.nav_5y > 0 then (power(a.nav / a.nav_5y, 1.0/5.0) - 1) * 100 end as return_5y,
      r.volatility_3y * 100 as volatility_3y,
      r.max_drawdown_3y * 100 as max_drawdown_3y
    from anchors a
    left join risk r on r.scheme_code=a.scheme_code
  ),
  upserted as (
    insert into public.scheme_returns
      (scheme_code, nav_date, return_1y, return_3y, return_5y, volatility_3y, max_drawdown_3y, calculated_at)
    select scheme_code, nav_date, return_1y, return_3y, return_5y, volatility_3y, max_drawdown_3y, now()
    from calculated
    on conflict (scheme_code) do update set
      nav_date=excluded.nav_date, return_1y=excluded.return_1y,
      return_3y=excluded.return_3y, return_5y=excluded.return_5y,
      volatility_3y=excluded.volatility_3y,
      max_drawdown_3y=excluded.max_drawdown_3y,
      calculated_at=excluded.calculated_at
    returning 1
  )
  select count(*) into v_count from upserted;
  return v_count;
end;
$$;

revoke all on function public.refresh_scheme_returns(text) from public, anon, authenticated;
grant execute on function public.refresh_scheme_returns(text) to service_role;

-- Original migration 20261214060325: phase_2_correct_one_year_return_formula
create or replace function public.refresh_scheme_returns(p_scheme_code text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer := 0;
begin
  with targets as (
    select s.scheme_code from public.schemes s
    where p_scheme_code is null or s.scheme_code = p_scheme_code
  ),
  latest as (
    select distinct on (n.scheme_code) n.scheme_code, n.nav_date, n.nav
    from public.nav_history n join targets t on t.scheme_code=n.scheme_code
    order by n.scheme_code, n.nav_date desc
  ),
  anchors as (
    select l.scheme_code, l.nav_date, l.nav,
      (select n.nav from public.nav_history n where n.scheme_code=l.scheme_code and n.nav_date <= (l.nav_date - interval '1 year')::date order by n.nav_date desc limit 1) as nav_1y,
      (select n.nav from public.nav_history n where n.scheme_code=l.scheme_code and n.nav_date <= (l.nav_date - interval '3 years')::date order by n.nav_date desc limit 1) as nav_3y,
      (select n.nav from public.nav_history n where n.scheme_code=l.scheme_code and n.nav_date <= (l.nav_date - interval '5 years')::date order by n.nav_date desc limit 1) as nav_5y
    from latest l
  ),
  daily as (
    select n.scheme_code, n.nav_date, n.nav,
      lag(n.nav) over (partition by n.scheme_code order by n.nav_date) as prev_nav,
      max(n.nav) over (partition by n.scheme_code order by n.nav_date rows between unbounded preceding and current row) as running_peak
    from public.nav_history n join latest l on l.scheme_code=n.scheme_code
    where n.nav_date >= (l.nav_date - interval '3 years')::date
  ),
  risk as (
    select scheme_code,
      stddev_samp((nav / nullif(prev_nav,0)) - 1) * sqrt(252::numeric) as volatility_3y,
      min((nav / nullif(running_peak,0)) - 1) as max_drawdown_3y
    from daily where prev_nav is not null group by scheme_code
  ),
  calculated as (
    select a.scheme_code, a.nav_date,
      case when a.nav_1y > 0 then (a.nav / a.nav_1y - 1) * 100 end as return_1y,
      case when a.nav_3y > 0 then (power(a.nav / a.nav_3y, 1.0/3.0) - 1) * 100 end as return_3y,
      case when a.nav_5y > 0 then (power(a.nav / a.nav_5y, 1.0/5.0) - 1) * 100 end as return_5y,
      r.volatility_3y * 100 as volatility_3y,
      r.max_drawdown_3y * 100 as max_drawdown_3y
    from anchors a left join risk r on r.scheme_code=a.scheme_code
  ),
  upserted as (
    insert into public.scheme_returns
      (scheme_code, nav_date, return_1y, return_3y, return_5y, volatility_3y, max_drawdown_3y, calculated_at)
    select scheme_code, nav_date, return_1y, return_3y, return_5y, volatility_3y, max_drawdown_3y, now()
    from calculated
    on conflict (scheme_code) do update set
      nav_date=excluded.nav_date, return_1y=excluded.return_1y,
      return_3y=excluded.return_3y, return_5y=excluded.return_5y,
      volatility_3y=excluded.volatility_3y,
      max_drawdown_3y=excluded.max_drawdown_3y,
      calculated_at=excluded.calculated_at
    returning 1
  )
  select count(*) into v_count from upserted;
  return v_count;
end;
$$;
revoke all on function public.refresh_scheme_returns(text) from public, anon, authenticated;
grant execute on function public.refresh_scheme_returns(text) to service_role;

-- Original migration 20261214081511: phase_3_fund_watchlist
-- Phase 3: authenticated personal fund watchlist.
-- Apply only after explicit database migration approval.
create table if not exists public.fund_watchlist (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  scheme_code text not null references public.schemes(scheme_code) on delete cascade,
  created_at timestamptz not null default now(),
  unique(user_id, scheme_code)
);
create index if not exists fund_watchlist_user_created_idx
  on public.fund_watchlist(user_id, created_at desc);
alter table public.fund_watchlist enable row level security;
drop policy if exists "Users read own fund watchlist" on public.fund_watchlist;
create policy "Users read own fund watchlist" on public.fund_watchlist
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Users add own fund watchlist" on public.fund_watchlist;
create policy "Users add own fund watchlist" on public.fund_watchlist
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "Users remove own fund watchlist" on public.fund_watchlist;
create policy "Users remove own fund watchlist" on public.fund_watchlist
  for delete to authenticated using (auth.uid() = user_id);
grant select, insert, delete on public.fund_watchlist to authenticated;

-- Original migration 20261214081514: phase_4_portfolio_holdings
-- Phase 4: user-owned portfolio holdings.
-- Apply to Supabase only after explicit database migration approval.
create table if not exists public.portfolio_holdings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  scheme_code text not null references public.schemes(scheme_code) on delete restrict,
  units numeric(24,8) not null check (units > 0),
  invested_amount numeric(18,2) not null check (invested_amount >= 0),
  purchase_date date not null default current_date,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists portfolio_holdings_user_idx
  on public.portfolio_holdings(user_id, created_at desc);
alter table public.portfolio_holdings enable row level security;
drop policy if exists "Users read own portfolio holdings" on public.portfolio_holdings;
create policy "Users read own portfolio holdings" on public.portfolio_holdings
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Users add own portfolio holdings" on public.portfolio_holdings;
create policy "Users add own portfolio holdings" on public.portfolio_holdings
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "Users update own portfolio holdings" on public.portfolio_holdings;
create policy "Users update own portfolio holdings" on public.portfolio_holdings
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "Users delete own portfolio holdings" on public.portfolio_holdings;
create policy "Users delete own portfolio holdings" on public.portfolio_holdings
  for delete to authenticated using (auth.uid() = user_id);
grant select, insert, update, delete on public.portfolio_holdings to authenticated;

-- Original migration 20261214081518: phase_5_nfo_ipo_information
-- Phase 5: NFO and IPO information tables.
-- Commit only; do not apply to Supabase without explicit approval.
create table if not exists public.nfo_updates (
 id uuid primary key default gen_random_uuid(),
 fund_name text not null check (char_length(fund_name) between 2 and 180),
 amc_name text not null check (char_length(amc_name) between 2 and 160),
 open_date date,
 close_date date,
 launch_status text not null default 'upcoming' check (launch_status in ('upcoming','open','closed','allotted','listed')),
 min_sip_amount numeric(12,2) check (min_sip_amount is null or min_sip_amount >= 0),
 details text,
 official_url text,
 is_published boolean not null default false,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.ipo_updates (
 id uuid primary key default gen_random_uuid(),
 company_name text not null check (char_length(company_name) between 2 and 180),
 open_date date,
 close_date date,
 listing_date date,
 price_band text,
 issue_size text,
 ipo_status text not null default 'upcoming' check (ipo_status in ('upcoming','open','closed','allotted','listed')),
 details text,
 official_url text,
 is_published boolean not null default false,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists nfo_updates_public_idx on public.nfo_updates(is_published,open_date);
create index if not exists ipo_updates_public_idx on public.ipo_updates(is_published,open_date);
alter table public.nfo_updates enable row level security;
alter table public.ipo_updates enable row level security;
drop policy if exists "Public read published NFOs" on public.nfo_updates;
create policy "Public read published NFOs" on public.nfo_updates for select to anon,authenticated using (is_published or (select public.is_current_user_admin()));
drop policy if exists "Admin manage NFOs" on public.nfo_updates;
create policy "Admin manage NFOs" on public.nfo_updates for all to authenticated using ((select public.is_current_user_admin())) with check ((select public.is_current_user_admin()));
drop policy if exists "Public read published IPOs" on public.ipo_updates;
create policy "Public read published IPOs" on public.ipo_updates for select to anon,authenticated using (is_published or (select public.is_current_user_admin()));
drop policy if exists "Admin manage IPOs" on public.ipo_updates;
create policy "Admin manage IPOs" on public.ipo_updates for all to authenticated using ((select public.is_current_user_admin())) with check ((select public.is_current_user_admin()));
grant select on public.nfo_updates,public.ipo_updates to anon,authenticated;
grant insert,update,delete on public.nfo_updates,public.ipo_updates to authenticated;

-- Original migration 20261214081521: phase_6_featured_funds
-- Phase 6: featured mutual fund poster catalogue and public assets.
-- Commit only. Apply to Supabase only after explicit approval.
create table if not exists public.featured_funds (
 id uuid primary key default gen_random_uuid(),
 title text not null check (char_length(title) between 2 and 180),
 amc_name text,
 description text,
 poster_path text,
 logo_path text,
 return_1y numeric(10,4),
 return_3y numeric(10,4),
 return_5y numeric(10,4),
 cta_label text not null default 'Explore mutual funds',
 display_order integer not null default 0,
 is_published boolean not null default false,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists featured_funds_public_idx on public.featured_funds(is_published,display_order);
alter table public.featured_funds enable row level security;
drop policy if exists "Public read published featured funds" on public.featured_funds;
create policy "Public read published featured funds" on public.featured_funds for select to anon,authenticated using (is_published or (select public.is_current_user_admin()));
drop policy if exists "Admin manage featured funds" on public.featured_funds;
create policy "Admin manage featured funds" on public.featured_funds for all to authenticated using ((select public.is_current_user_admin())) with check ((select public.is_current_user_admin()));
grant select on public.featured_funds to anon,authenticated;
grant insert,update,delete on public.featured_funds to authenticated;
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('featured-posters','featured-posters',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing; -- Preserve existing bucket configuration.
drop policy if exists "Public read featured poster assets" on storage.objects;
create policy "Public read featured poster assets" on storage.objects for select to anon,authenticated using (bucket_id='featured-posters');
drop policy if exists "Admin upload featured poster assets" on storage.objects;
create policy "Admin upload featured poster assets" on storage.objects for insert to authenticated with check (bucket_id='featured-posters' and (select public.is_current_user_admin()));
drop policy if exists "Admin update featured poster assets" on storage.objects;
create policy "Admin update featured poster assets" on storage.objects for update to authenticated using (bucket_id='featured-posters' and (select public.is_current_user_admin())) with check (bucket_id='featured-posters' and (select public.is_current_user_admin()));
drop policy if exists "Admin delete featured poster assets" on storage.objects;
create policy "Admin delete featured poster assets" on storage.objects for delete to authenticated using (bucket_id='featured-posters' and (select public.is_current_user_admin()));

-- Original migration 20261214081525: phase_7_admin_scheme_meta_csv_policy
-- Phase 7: allow verified Admin accounts to maintain scheme metadata via CSV.
-- Commit only; apply to Supabase only after explicit approval.
drop policy if exists "Admin manage scheme metadata" on public.scheme_meta;
create policy "Admin manage scheme metadata" on public.scheme_meta
 for all to authenticated
 using ((select public.is_current_user_admin()))
 with check ((select public.is_current_user_admin()));
grant select,insert,update,delete on public.scheme_meta to authenticated;

-- Original migration 20261214083808: phase_3_4_rls_initplan_performance_optimization
drop policy if exists "Users add own fund watchlist" on public.fund_watchlist;
create policy "Users add own fund watchlist" on public.fund_watchlist
for insert to authenticated with check ((select auth.uid()) = user_id);

drop policy if exists "Users read own fund watchlist" on public.fund_watchlist;
create policy "Users read own fund watchlist" on public.fund_watchlist
for select to authenticated using ((select auth.uid()) = user_id);

drop policy if exists "Users remove own fund watchlist" on public.fund_watchlist;
create policy "Users remove own fund watchlist" on public.fund_watchlist
for delete to authenticated using ((select auth.uid()) = user_id);

drop policy if exists "Users add own portfolio holdings" on public.portfolio_holdings;
create policy "Users add own portfolio holdings" on public.portfolio_holdings
for insert to authenticated with check ((select auth.uid()) = user_id);

drop policy if exists "Users delete own portfolio holdings" on public.portfolio_holdings;
create policy "Users delete own portfolio holdings" on public.portfolio_holdings
for delete to authenticated using ((select auth.uid()) = user_id);

drop policy if exists "Users read own portfolio holdings" on public.portfolio_holdings;
create policy "Users read own portfolio holdings" on public.portfolio_holdings
for select to authenticated using ((select auth.uid()) = user_id);

drop policy if exists "Users update own portfolio holdings" on public.portfolio_holdings;
create policy "Users update own portfolio holdings" on public.portfolio_holdings
for update to authenticated using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

-- Original migration 20261214083902: consolidate_public_admin_read_policies
-- Consolidate overlapping SELECT policies while preserving public reads and admin writes.
drop policy if exists "Admin manage featured funds" on public.featured_funds;
drop policy if exists "Public read published featured funds" on public.featured_funds;
create policy "Public read published featured funds" on public.featured_funds
for select to anon, authenticated using (is_published);
create policy "Admin read all featured funds" on public.featured_funds
for select to authenticated using ((select public.is_current_user_admin()));
create policy "Admin insert featured funds" on public.featured_funds
for insert to authenticated with check ((select is_current_user_admin()));
create policy "Admin update featured funds" on public.featured_funds
for update to authenticated using ((select is_current_user_admin())) with check ((select is_current_user_admin()));
create policy "Admin delete featured funds" on public.featured_funds
for delete to authenticated using ((select is_current_user_admin()));

drop policy if exists "Admin manage IPOs" on public.ipo_updates;
drop policy if exists "Public read published IPOs" on public.ipo_updates;
create policy "Public read published IPOs" on public.ipo_updates
for select to anon, authenticated using (is_published);
create policy "Admin read all IPOs" on public.ipo_updates
for select to authenticated using ((select public.is_current_user_admin()));
create policy "Admin insert IPOs" on public.ipo_updates
for insert to authenticated with check ((select is_current_user_admin()));
create policy "Admin update IPOs" on public.ipo_updates
for update to authenticated using ((select is_current_user_admin())) with check ((select is_current_user_admin()));
create policy "Admin delete IPOs" on public.ipo_updates
for delete to authenticated using ((select is_current_user_admin()));

drop policy if exists "Admin manage NFOs" on public.nfo_updates;
drop policy if exists "Public read published NFOs" on public.nfo_updates;
create policy "Public read published NFOs" on public.nfo_updates
for select to anon, authenticated using (is_published);
create policy "Admin read all NFOs" on public.nfo_updates
for select to authenticated using ((select public.is_current_user_admin()));
create policy "Admin insert NFOs" on public.nfo_updates
for insert to authenticated with check ((select is_current_user_admin()));
create policy "Admin update NFOs" on public.nfo_updates
for update to authenticated using ((select is_current_user_admin())) with check ((select is_current_user_admin()));
create policy "Admin delete NFOs" on public.nfo_updates
for delete to authenticated using ((select is_current_user_admin()));

drop policy if exists "Admin manage scheme metadata" on public.scheme_meta;
drop policy if exists "Public can read scheme metadata" on public.scheme_meta;
create policy "Read scheme metadata or admin" on public.scheme_meta
for select to anon, authenticated using (true);
create policy "Admin insert scheme metadata" on public.scheme_meta
for insert to authenticated with check ((select is_current_user_admin()));
create policy "Admin update scheme metadata" on public.scheme_meta
for update to authenticated using ((select is_current_user_admin())) with check ((select is_current_user_admin()));
create policy "Admin delete scheme metadata" on public.scheme_meta
for delete to authenticated using ((select is_current_user_admin()));

-- Original migration 20261214084633: harden_public_table_grants
-- Restrict privilege changes to the objects restored by this migration.
-- Do not alter grants on unrelated application tables in the public schema.
REVOKE ALL PRIVILEGES ON TABLE
  public.profiles, public.profile_identity, public.schemes, public.nav_history,
  public.scheme_returns, public.scheme_meta, public.fund_watchlist,
  public.portfolio_holdings, public.nfo_updates, public.ipo_updates,
  public.featured_funds
FROM anon;

GRANT SELECT ON TABLE public.schemes, public.nav_history, public.scheme_returns,
  public.scheme_meta, public.featured_funds, public.ipo_updates, public.nfo_updates TO anon;

REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLE
  public.profiles, public.profile_identity, public.schemes, public.nav_history,
  public.scheme_returns, public.scheme_meta, public.fund_watchlist,
  public.portfolio_holdings, public.nfo_updates, public.ipo_updates,
  public.featured_funds
FROM anon, authenticated;

-- Original migration 20261214084647: auto_create_profile_on_auth_signup
CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles (user_id, full_name, mobile, role)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data ->> 'full_name', ''),
    COALESCE(NEW.raw_user_meta_data ->> 'mobile', ''),
    'user'
  )
  ON CONFLICT (user_id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created_profile ON auth.users;
CREATE TRIGGER on_auth_user_created_profile
AFTER INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.handle_new_auth_user();

-- Original migration 20261214084700: lock_down_signup_trigger_function
REVOKE EXECUTE ON FUNCTION public.handle_new_auth_user() FROM PUBLIC, anon, authenticated;

