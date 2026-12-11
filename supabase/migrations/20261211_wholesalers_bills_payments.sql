-- Wholesalers, bills, bill items, and recorded payments.
-- Safe to re-run. Apply manually in the Supabase SQL editor.

create extension if not exists "pgcrypto";

create table if not exists public.wholesalers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  firm_name text,
  gst_no text,
  phone text,
  address text,
  expected_pay_date date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

alter table public.wholesalers
  add column if not exists name text not null default '',
  add column if not exists firm_name text,
  add column if not exists gst_no text,
  add column if not exists phone text,
  add column if not exists address text,
  add column if not exists expected_pay_date date,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists deleted_at timestamptz;

do $$
begin
  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'wholesalers'
      and column_name = 'expected_pay_date'
      and data_type = 'timestamp with time zone'
  ) then
    alter table public.wholesalers
      alter column expected_pay_date type date
      using expected_pay_date::date;
  end if;
end
$$;

create table if not exists public.bills (
  id uuid primary key default gen_random_uuid(),
  bill_no text,
  customer_type text not null check (customer_type in ('wholesaler', 'retail')),
  wholesaler_id uuid references public.wholesalers(id),
  customer_name text not null,
  subtotal numeric not null default 0,
  discount_percent numeric not null default 0,
  total numeric not null default 0,
  paid numeric not null default 0,
  due numeric not null default 0,
  payment_mode text check (payment_mode in ('cash', 'online')),
  will_pay_on timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

alter table public.bills
  add column if not exists bill_no text,
  add column if not exists customer_type text not null default 'retail',
  add column if not exists wholesaler_id uuid references public.wholesalers(id),
  add column if not exists customer_name text not null default '',
  add column if not exists subtotal numeric not null default 0,
  add column if not exists discount_percent numeric not null default 0,
  add column if not exists total numeric not null default 0,
  add column if not exists paid numeric not null default 0,
  add column if not exists due numeric not null default 0,
  add column if not exists payment_mode text,
  add column if not exists will_pay_on timestamptz,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists deleted_at timestamptz;

create table if not exists public.bill_items (
  id uuid primary key default gen_random_uuid(),
  bill_id uuid not null references public.bills(id) on delete cascade,
  bangle_id uuid references public.bangles(id),
  type text,
  colour text,
  size text,
  unit text,
  sets integer not null default 0,
  boxes integer not null default 0,
  price numeric not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

alter table public.bill_items
  add column if not exists bill_id uuid references public.bills(id) on delete cascade,
  add column if not exists bangle_id uuid references public.bangles(id),
  add column if not exists type text,
  add column if not exists colour text,
  add column if not exists size text,
  add column if not exists unit text,
  add column if not exists sets integer not null default 0,
  add column if not exists boxes integer not null default 0,
  add column if not exists price numeric not null default 0,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists deleted_at timestamptz;

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  wholesaler_id uuid not null references public.wholesalers(id),
  bill_id uuid references public.bills(id),
  amount numeric not null default 0,
  mode text not null default 'cash' check (mode in ('online', 'cash')),
  paid_on timestamptz not null default now(),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

alter table public.payments
  add column if not exists wholesaler_id uuid references public.wholesalers(id),
  add column if not exists bill_id uuid references public.bills(id),
  add column if not exists amount numeric not null default 0,
  add column if not exists mode text not null default 'cash',
  add column if not exists paid_on timestamptz not null default now(),
  add column if not exists note text,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists deleted_at timestamptz;

alter table public.wholesalers enable row level security;
alter table public.bills enable row level security;
alter table public.bill_items enable row level security;
alter table public.payments enable row level security;

drop policy if exists wholesalers_admin_all on public.wholesalers;
create policy wholesalers_admin_all on public.wholesalers
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists bills_admin_all on public.bills;
create policy bills_admin_all on public.bills
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists bill_items_admin_all on public.bill_items;
create policy bill_items_admin_all on public.bill_items
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists payments_admin_all on public.payments;
create policy payments_admin_all on public.payments
  for all using (public.is_admin()) with check (public.is_admin());

grant select, insert, update, delete on public.wholesalers to authenticated;
grant select, insert, update, delete on public.bills to authenticated;
grant select, insert, update, delete on public.bill_items to authenticated;
grant select, insert, update, delete on public.payments to authenticated;

drop trigger if exists trg_wholesalers_touch on public.wholesalers;
create trigger trg_wholesalers_touch
  before update on public.wholesalers
  for each row execute function public.touch_updated_at();

drop trigger if exists trg_bills_touch on public.bills;
create trigger trg_bills_touch
  before update on public.bills
  for each row execute function public.touch_updated_at();

drop trigger if exists trg_bill_items_touch on public.bill_items;
create trigger trg_bill_items_touch
  before update on public.bill_items
  for each row execute function public.touch_updated_at();

drop trigger if exists trg_payments_touch on public.payments;
create trigger trg_payments_touch
  before update on public.payments
  for each row execute function public.touch_updated_at();

create index if not exists idx_wholesalers_updated_at
  on public.wholesalers(updated_at);
create index if not exists idx_bills_wholesaler_id
  on public.bills(wholesaler_id);
create index if not exists idx_bill_items_bill_id
  on public.bill_items(bill_id);
create index if not exists idx_payments_wholesaler_id
  on public.payments(wholesaler_id);
create index if not exists idx_payments_bill_id
  on public.payments(bill_id);
create index if not exists idx_payments_paid_on
  on public.payments(paid_on);

notify pgrst, 'reload schema';
