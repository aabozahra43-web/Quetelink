-- =========================================================
-- QuoteLink — Supabase / Postgres schema
-- Run this whole file once in:
-- Supabase Dashboard > SQL Editor > New query > Run
-- Safe to re-run (uses IF NOT EXISTS / DROP ... IF EXISTS).
-- =========================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------
-- 1. PROFILES — one row per user, created automatically on signup
-- ---------------------------------------------------------
create table if not exists public.profiles (
  id                    uuid primary key references auth.users(id) on delete cascade,
  email                 text,
  business_name         text not null default '',
  logo_url              text not null default '',
  phone                 text not null default '',
  address               text not null default '',
  tax_id                text not null default '',
  default_currency      text not null default 'USD',
  default_tax_percent   numeric(5,2) not null default 0,
  default_payment_terms text not null default 'Net 15',
  payment_instructions  text not null default '',
  default_terms         text not null default '',
  is_pro                boolean not null default false,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  constraint profiles_default_tax_chk check (default_tax_percent >= 0 and default_tax_percent <= 100),
  constraint profiles_payment_terms_chk check (
    default_payment_terms in ('Due on Receipt', 'Net 7', 'Net 15', 'Net 30')
  ),
  constraint profiles_currency_chk check (
    default_currency in ('USD', 'CAD', 'AUD', 'GBP', 'EUR', 'SAR', 'AED', 'EGP')
  )
);

-- ---------------------------------------------------------
-- 2. QUOTES — holds both quotes (type = 'quote') and invoices (type = 'invoice')
--    user_id is NULL only for the public demo row.
-- ---------------------------------------------------------
create table if not exists public.quotes (
  id                    uuid primary key default gen_random_uuid(),
  user_id               uuid references auth.users(id) on delete cascade,
  is_demo               boolean not null default false,

  type                  text not null default 'quote',
  number                text not null,                 -- QT-1001 / INV-1001
  slug                  text not null unique,          -- random, used in /quote.html?slug=...
  status                text not null default 'draft',
  title                 text not null default '',

  -- Sender snapshot (copied from settings when the document is created,
  -- so old documents do not change when settings change)
  business_name         text not null default '',
  business_logo_url     text not null default '',
  business_email        text not null default '',
  business_phone        text not null default '',
  business_address      text not null default '',
  business_tax_id       text not null default '',

  -- Client
  client_name           text not null default '',
  client_company        text not null default '',
  client_email          text not null default '',
  client_phone          text not null default '',
  client_address        text not null default '',

  currency              text not null default 'USD',
  issue_date            date not null default current_date,
  due_date              date,                          -- expiry (quote) or due date (invoice)

  discount_type         text not null default 'none',
  discount_value        numeric(12,2) not null default 0,
  discount_amount       numeric(12,2) not null default 0,

  tax_enabled           boolean not null default false,
  tax_percent           numeric(5,2) not null default 0,
  tax_amount            numeric(12,2) not null default 0,

  subtotal              numeric(12,2) not null default 0,
  total                 numeric(12,2) not null default 0,
  amount_paid           numeric(12,2) not null default 0,

  notes                 text not null default '',
  terms                 text not null default '',
  payment_instructions  text not null default '',

  -- Client response (quotes) and timeline
  approver_name         text not null default '',
  approver_note         text not null default '',
  sent_at               timestamptz,
  viewed_at             timestamptz,
  approved_at           timestamptz,
  declined_at           timestamptz,
  paid_at               timestamptz,

  reminders_log         jsonb not null default '[]'::jsonb,

  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),

  constraint quotes_user_number_uniq unique (user_id, number),
  constraint quotes_type_chk check (type in ('quote', 'invoice')),
  constraint quotes_status_chk check (
    status in ('draft', 'sent', 'viewed', 'approved', 'declined', 'unpaid', 'partial', 'paid', 'overdue')
  ),
  constraint quotes_discount_type_chk check (discount_type in ('none', 'fixed', 'percent')),
  constraint quotes_currency_chk check (
    currency in ('USD', 'CAD', 'AUD', 'GBP', 'EUR', 'SAR', 'AED', 'EGP')
  ),
  constraint quotes_amounts_chk check (
    subtotal >= 0 and total >= 0 and amount_paid >= 0 and discount_value >= 0
    and tax_percent >= 0 and tax_percent <= 100
  ),
  constraint quotes_demo_has_no_owner_chk check (is_demo = false or user_id is null)
);

create index if not exists quotes_user_created_idx on public.quotes (user_id, created_at desc);

-- ---------------------------------------------------------
-- 3. QUOTE_ITEMS — line items
-- ---------------------------------------------------------
create table if not exists public.quote_items (
  id          uuid primary key default gen_random_uuid(),
  quote_id    uuid not null references public.quotes(id) on delete cascade,
  position    int not null default 0,
  description text not null default '',
  quantity    numeric(12,2) not null default 1 check (quantity >= 0),
  unit_price  numeric(12,2) not null default 0 check (unit_price >= 0),
  line_total  numeric(12,2) generated always as (round(quantity * unit_price, 2)) stored
);

create index if not exists quote_items_quote_idx on public.quote_items (quote_id, position);

-- ---------------------------------------------------------
-- 4. PURCHASE_REQUESTS — "Buy Full License" modal submissions
-- ---------------------------------------------------------
create table if not exists public.purchase_requests (
  id            uuid primary key default gen_random_uuid(),
  name          text not null check (char_length(name) between 1 and 120),
  email         text not null check (char_length(email) between 3 and 200),
  business_name text not null default '' check (char_length(business_name) <= 200),
  message       text not null default '' check (char_length(message) <= 2000),
  source        text not null default 'landing',
  created_at    timestamptz not null default now()
);

-- ---------------------------------------------------------
-- 5. TRIGGERS
-- ---------------------------------------------------------

-- 5a. Keep updated_at fresh
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

drop trigger if exists quotes_set_updated_at on public.quotes;
create trigger quotes_set_updated_at
before update on public.quotes
for each row execute function public.set_updated_at();

-- 5b. Auto-create a profile when someone signs up.
--     login.html can pass { data: { business_name: '...' } } in signUp().
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, email, business_name)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data ->> 'business_name', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- 5c. Server-side enforcement of the free plan limit (3 documents).
--     Converting a quote to an invoice is an UPDATE, so it is never blocked.
create or replace function public.enforce_free_document_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_pro boolean;
  v_count  int;
begin
  if new.user_id is null then
    return new;                       -- demo rows and seed data
  end if;

  select p.is_pro into v_is_pro from public.profiles p where p.id = new.user_id;
  v_is_pro := coalesce(v_is_pro, false);

  if not v_is_pro then
    select count(*) into v_count from public.quotes q where q.user_id = new.user_id;
    if v_count >= 3 then
      raise exception 'FREE_LIMIT_REACHED' using errcode = 'P0001';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists quotes_enforce_free_limit on public.quotes;
create trigger quotes_enforce_free_limit
before insert on public.quotes
for each row execute function public.enforce_free_document_limit();

-- ---------------------------------------------------------
-- 6. ROW LEVEL SECURITY
-- ---------------------------------------------------------
alter table public.profiles          enable row level security;
alter table public.quotes            enable row level security;
alter table public.quote_items       enable row level security;
alter table public.purchase_requests enable row level security;

-- 6a. Profiles: users see and edit only their own row
drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own"
on public.profiles for select
to authenticated
using (id = auth.uid());

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
on public.profiles for update
to authenticated
using (id = auth.uid())
with check (id = auth.uid());

-- Users must NOT be able to flip their own is_pro flag.
-- Remove the table-wide UPDATE privilege, then grant only the editable columns.
revoke update on public.profiles from authenticated;
revoke update on public.profiles from anon;
grant update (
  business_name, logo_url, phone, address, tax_id,
  default_currency, default_tax_percent, default_payment_terms,
  payment_instructions, default_terms
) on public.profiles to authenticated;

-- 6b. Quotes / invoices: owners only. Demo rows are never editable by anyone.
drop policy if exists "quotes_select_own" on public.quotes;
create policy "quotes_select_own"
on public.quotes for select
to authenticated
using (user_id = auth.uid());

drop policy if exists "quotes_insert_own" on public.quotes;
create policy "quotes_insert_own"
on public.quotes for insert
to authenticated
with check (user_id = auth.uid() and is_demo = false);

drop policy if exists "quotes_update_own" on public.quotes;
create policy "quotes_update_own"
on public.quotes for update
to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid() and is_demo = false);

drop policy if exists "quotes_delete_own" on public.quotes;
create policy "quotes_delete_own"
on public.quotes for delete
to authenticated
using (user_id = auth.uid());

-- 6c. Quote items: allowed only when the parent quote belongs to the user
drop policy if exists "quote_items_all_own" on public.quote_items;
create policy "quote_items_all_own"
on public.quote_items for all
to authenticated
using (
  exists (
    select 1 from public.quotes q
    where q.id = quote_items.quote_id and q.user_id = auth.uid()
  )
)
with check (
  exists (
    select 1 from public.quotes q
    where q.id = quote_items.quote_id and q.user_id = auth.uid() and q.is_demo = false
  )
);

-- 6d. Purchase requests: anyone (including logged-out visitors) can submit.
--     Nobody can read them through the API; read them in the Supabase dashboard.
drop policy if exists "purchase_requests_insert_anyone" on public.purchase_requests;
create policy "purchase_requests_insert_anyone"
on public.purchase_requests for insert
to anon, authenticated
with check (true);

-- ---------------------------------------------------------
-- 7. PUBLIC FUNCTIONS (used by quote.html — no login required)
--    Visitors never get direct table access; they only call these
--    functions with a slug, and each function returns only what it must.
-- ---------------------------------------------------------

-- 7a. Read one shared document (with its items and business details)
create or replace function public.get_public_document(p_slug text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  q        public.quotes;
  v_is_pro boolean;
  v_items  jsonb;
begin
  select * into q from public.quotes where slug = p_slug;

  -- Drafts are never public. Demo is always public.
  if not found or (q.status = 'draft' and q.is_demo = false) then
    return null;
  end if;

  select p.is_pro into v_is_pro from public.profiles p where p.id = q.user_id;
  v_is_pro := coalesce(v_is_pro, false);

  select coalesce(jsonb_agg(
           jsonb_build_object(
             'position',    i.position,
             'description', i.description,
             'quantity',    i.quantity,
             'unit_price',  i.unit_price,
             'line_total',  i.line_total
           ) order by i.position
         ), '[]'::jsonb)
    into v_items
    from public.quote_items i
   where i.quote_id = q.id;

  return jsonb_build_object(
    'id',                   q.id,
    'type',                 q.type,
    'number',               q.number,
    'slug',                 q.slug,
    'status',               q.status,
    'title',                q.title,
    'is_demo',              q.is_demo,
    'show_powered_by',      not v_is_pro,
    'business_name',        q.business_name,
    'business_logo_url',    q.business_logo_url,
    'business_email',       q.business_email,
    'business_phone',       q.business_phone,
    'business_address',     q.business_address,
    'business_tax_id',      q.business_tax_id,
    'client_name',          q.client_name,
    'client_company',       q.client_company,
    'client_email',         q.client_email,
    'client_phone',         q.client_phone,
    'client_address',       q.client_address,
    'currency',             q.currency,
    'issue_date',           q.issue_date,
    'due_date',             q.due_date,
    'discount_type',        q.discount_type,
    'discount_value',       q.discount_value,
    'discount_amount',      q.discount_amount,
    'tax_enabled',          q.tax_enabled,
    'tax_percent',          q.tax_percent,
    'tax_amount',           q.tax_amount,
    'subtotal',             q.subtotal,
    'total',                q.total,
    'amount_paid',          q.amount_paid,
    'notes',                q.notes,
    'terms',                q.terms,
    'payment_instructions', q.payment_instructions,
    'approver_name',        q.approver_name,
    'approver_note',        q.approver_note,
    'approved_at',          q.approved_at,
    'declined_at',          q.declined_at,
    'paid_at',              q.paid_at,
    'items',                v_items
  );
end;
$$;

-- 7b. Mark a sent document as viewed (only when the visitor is NOT the owner)
create or replace function public.mark_document_viewed(p_slug text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.quotes
     set status    = 'viewed',
         viewed_at = now()
   where slug = p_slug
     and status = 'sent'
     and is_demo = false
     and user_id is distinct from auth.uid();
end;
$$;

-- 7c. Client approves or declines a quote
create or replace function public.respond_to_quote(
  p_slug   text,
  p_action text,
  p_name   text,
  p_note   text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  q        public.quotes;
  v_name   text := btrim(coalesce(p_name, ''));
  v_note   text := left(btrim(coalesce(p_note, '')), 1000);
  v_status text;
begin
  if p_action not in ('approve', 'decline') then
    raise exception 'INVALID_ACTION';
  end if;

  if char_length(v_name) < 2 or char_length(v_name) > 120 then
    raise exception 'INVALID_NAME';
  end if;

  select * into q from public.quotes where slug = p_slug;
  if not found or q.type <> 'quote' then
    raise exception 'NOT_FOUND';
  end if;

  -- Only open quotes can be answered
  if q.status not in ('sent', 'viewed') then
    return jsonb_build_object('ok', false, 'status', q.status);
  end if;

  v_status := case when p_action = 'approve' then 'approved' else 'declined' end;

  -- Demo mode: show the outcome but never save it, so the demo stays reusable
  if q.is_demo then
    return jsonb_build_object('ok', true, 'demo', true, 'status', v_status);
  end if;

  update public.quotes
     set status        = v_status,
         approver_name = v_name,
         approver_note = v_note,
         approved_at   = case when p_action = 'approve' then now() else approved_at end,
         declined_at   = case when p_action = 'decline' then now() else declined_at end
   where id = q.id;

  return jsonb_build_object('ok', true, 'demo', false, 'status', v_status);
end;
$$;

-- Allow both logged-out visitors and logged-in users to call the public functions
grant execute on function public.get_public_document(text)            to anon, authenticated;
grant execute on function public.mark_document_viewed(text)           to anon, authenticated;
grant execute on function public.respond_to_quote(text, text, text, text) to anon, authenticated;

-- ---------------------------------------------------------
-- 8. SEED — one demo quote (public, no owner)
--    Visit: quote.html?slug=demo-hvac-quote
-- ---------------------------------------------------------
delete from public.quotes where slug = 'demo-hvac-quote';

with new_quote as (
  insert into public.quotes (
    user_id, is_demo, type, number, slug, status, title,
    business_name, business_logo_url, business_email, business_phone, business_address, business_tax_id,
    client_name, client_company, client_email, client_phone, client_address,
    currency, issue_date, due_date,
    discount_type, discount_value, discount_amount,
    tax_enabled, tax_percent, tax_amount,
    subtotal, total, amount_paid,
    notes, terms, payment_instructions,
    sent_at
  ) values (
    null, true, 'quote', 'QT-DEMO', 'demo-hvac-quote', 'sent', 'Heat Pump Replacement & Smart Thermostat',
    'Summit Comfort HVAC', '', 'quotes@summitcomfort-hvac.example', '(512) 555-0142',
    '4410 Burnet Rd, Austin, TX 78756', '74-1234567',
    'Jordan Ellis', 'Ellis Residence', 'jordan.ellis@example.com', '(512) 555-0198',
    '912 Oakmont Dr, Austin, TX 78704',
    'USD', '2026-12-20', '2027-01-31',
    'none', 0, 0,
    true, 8.25, 684.34,
    8295.00, 8979.34, 0,
    'Installation includes removal and disposal of the existing unit, new condensate line, and a 90-day labor warranty. Pricing reflects current equipment availability.',
    'Quote valid for 30 days. A 50% deposit is due on scheduling; the balance is due on completion. Equipment warranty is provided by the manufacturer.',
    'Pay by check payable to Summit Comfort HVAC or by card through the link provided at scheduling.',
    now()
  )
  returning id
)
insert into public.quote_items (quote_id, position, description, quantity, unit_price)
select new_quote.id, v.position, v.description, v.quantity, v.unit_price
from new_quote,
(values
  (1, 'Load calculation and system inspection',          1::numeric, 185.00::numeric),
  (2, '4-ton high-efficiency heat pump (16 SEER2)',      1::numeric, 6400.00::numeric),
  (3, 'Installation labor (2 technicians, 1 day)',       1::numeric, 1450.00::numeric),
  (4, 'Smart Wi-Fi thermostat with installation',        1::numeric, 260.00::numeric)
) as v(position, description, quantity, unit_price);