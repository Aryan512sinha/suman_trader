create extension if not exists "pgcrypto";

create table if not exists public.supplier_purchases (
  id uuid primary key default gen_random_uuid(),
  firm_name text not null,
  location text,
  phone text,
  bangle_description text not null,
  quantity integer not null check (quantity > 0),
  total_amount numeric(12, 2) not null check (total_amount > 0),
  delivered_at date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.supplier_purchase_payments (
  id uuid primary key default gen_random_uuid(),
  supplier_purchase_id uuid not null
    references public.supplier_purchases(id) on delete cascade,
  amount numeric(12, 2) not null check (amount > 0),
  mode text not null check (mode in ('cash', 'online')),
  paid_on timestamptz not null default now(),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

alter table public.supplier_purchases enable row level security;
alter table public.supplier_purchase_payments enable row level security;

drop policy if exists supplier_purchases_admin_all
  on public.supplier_purchases;
create policy supplier_purchases_admin_all on public.supplier_purchases
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists supplier_purchase_payments_admin_all
  on public.supplier_purchase_payments;
create policy supplier_purchase_payments_admin_all
  on public.supplier_purchase_payments
  for all using (public.is_admin()) with check (public.is_admin());

grant select, insert, update, delete
  on public.supplier_purchases to authenticated;
grant select, insert, update, delete
  on public.supplier_purchase_payments to authenticated;

drop trigger if exists trg_supplier_purchases_touch
  on public.supplier_purchases;
create trigger trg_supplier_purchases_touch
  before update on public.supplier_purchases
  for each row execute function public.touch_updated_at();

drop trigger if exists trg_supplier_purchase_payments_touch
  on public.supplier_purchase_payments;
create trigger trg_supplier_purchase_payments_touch
  before update on public.supplier_purchase_payments
  for each row execute function public.touch_updated_at();

create index if not exists idx_supplier_purchases_updated_at
  on public.supplier_purchases(updated_at);
create index if not exists idx_supplier_purchase_payments_purchase_id
  on public.supplier_purchase_payments(supplier_purchase_id);
create index if not exists idx_supplier_purchase_payments_updated_at
  on public.supplier_purchase_payments(updated_at);

notify pgrst, 'reload schema';
