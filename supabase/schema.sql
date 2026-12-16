-- ============================================================
-- Suman Traders — Supabase cloud schema
-- Run steps:
-- 1. Open Supabase Dashboard -> SQL Editor.
-- 2. Paste this entire file and run once.
-- 3. Create your first admin user in Authentication -> Users.
-- 4. Run the snippet at the bottom to create that user's profile.
-- ============================================================

create extension if not exists "pgcrypto";

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null,
  role text not null check (role in ('admin','staff')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create or replace function public.is_admin()
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'admin'
  );
$$;

create table if not exists public.bangles (
  id uuid primary key default gen_random_uuid(),
  image_path text,
  type text not null default 'Others',
  description text,
  color text,
  size text,
  unit text,
  image_embedding jsonb,
  quantity int not null default 0 check (quantity >= 0),
  sets int not null default 0 check (sets >= 0),
  boxes int not null default 0 check (boxes >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  added_by uuid references public.profiles(id)
);

alter table public.bangles
  add column if not exists image_embedding jsonb;

alter table public.bangles
  add column if not exists sets int not null default 0,
  add column if not exists boxes int not null default 0;

update public.bangles
set sets = case when lower(coalesce(unit, '')) = 'set' then quantity else 0 end,
    boxes = case when lower(coalesce(unit, '')) in ('packet', 'box') then quantity else 0 end
where sets = 0 and boxes = 0 and quantity > 0;

create table if not exists public.wholesalers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  firm_name text,
  gst_no text,
  phone text,
  address text,
  opening_due numeric(12,2) not null default 0,
  expected_pay_date date,
  will_pay_on timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.bills (
  id uuid primary key default gen_random_uuid(),
  bill_no text,
  customer_type text not null check (customer_type in ('wholesaler','retail')),
  wholesaler_id uuid references public.wholesalers(id),
  customer_name text,
  subtotal numeric not null default 0,
  discount_percent numeric not null default 0,
  total numeric not null default 0,
  paid numeric not null default 0,
  due numeric not null default 0,
  payment_mode text check (payment_mode in ('cash','online')),
  will_pay_on timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.bill_items (
  id uuid primary key default gen_random_uuid(),
  bill_id uuid not null references public.bills(id) on delete cascade,
  bangle_id uuid references public.bangles(id),
  type text,
  colour text,
  size text,
  unit text,
  sets int not null default 0,
  boxes int not null default 0,
  price numeric not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  wholesaler_id uuid references public.wholesalers(id),
  bill_id uuid references public.bills(id),
  amount numeric not null,
  mode text not null check (mode in ('cash','online')),
  paid_on timestamptz not null default now(),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.shop_profile (
  id smallint primary key check (id = 1),
  shop_name text not null default 'SUMAN TRADERS',
  address text,
  phone text,
  gst_no text,
  email text,
  footer_note text,
  updated_at timestamptz not null default now()
);

-- updated_at trigger
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

do $$
declare t text;
begin
  for t in select unnest(array['profiles','bangles','wholesalers','bills','bill_items','payments','shop_profile']) loop
    execute format('drop trigger if exists trg_%s_touch on public.%s', t, t);
    execute format('create trigger trg_%s_touch before update on public.%s for each row execute function public.touch_updated_at()', t, t);
  end loop;
end $$;

-- indexes
create index if not exists idx_bangles_updated_at on public.bangles(updated_at);
create index if not exists idx_wholesalers_updated_at on public.wholesalers(updated_at);
create index if not exists idx_bills_updated_at on public.bills(updated_at);
create index if not exists idx_bill_items_updated_at on public.bill_items(updated_at);
create index if not exists idx_payments_paid_on on public.payments(paid_on);
create index if not exists idx_payments_updated_at on public.payments(updated_at);

-- RLS
alter table public.profiles enable row level security;
alter table public.bangles enable row level security;
alter table public.wholesalers enable row level security;
alter table public.bills enable row level security;
alter table public.bill_items enable row level security;
alter table public.payments enable row level security;
alter table public.shop_profile enable row level security;

-- profiles policies
create policy profiles_self_select on public.profiles for select using (id = auth.uid());
create policy profiles_admin_all on public.profiles for all using (public.is_admin()) with check (public.is_admin());

-- bangles policies
create policy bangles_staff_select on public.bangles for select using (auth.uid() is not null);
create policy bangles_staff_insert on public.bangles for insert with check (auth.uid() is not null);
create policy bangles_staff_update on public.bangles for update using (auth.uid() is not null) with check (auth.uid() is not null);
create policy bangles_admin_all on public.bangles for all using (public.is_admin()) with check (public.is_admin());

-- wholesalers/bills/bill_items/payments admin only
create policy wholesalers_admin_all on public.wholesalers for all using (public.is_admin()) with check (public.is_admin());
create policy bills_admin_all on public.bills for all using (public.is_admin()) with check (public.is_admin());
create policy bill_items_admin_all on public.bill_items for all using (public.is_admin()) with check (public.is_admin());
create policy payments_admin_all on public.payments for all using (public.is_admin()) with check (public.is_admin());
create policy shop_profile_admin_all on public.shop_profile for all using (public.is_admin()) with check (public.is_admin());
create policy shop_profile_authenticated_read on public.shop_profile
  for select using (auth.uid() is not null);

grant select, insert, update, delete on public.shop_profile to authenticated;

insert into public.shop_profile (id, shop_name, email)
values (1, 'SUMAN TRADERS', 'sumantrader12@gmail.com')
on conflict (id) do nothing;

-- adjust_stock RPC
create or replace function public.adjust_stock(p_id uuid, p_delta int)
returns void
language plpgsql
security definer
as $$
declare new_qty int;
begin
  update public.bangles
  set sets = case
        when lower(coalesce(unit, '')) = 'set' then sets + p_delta
        else sets
      end,
      boxes = case
        when lower(coalesce(unit, '')) in ('packet', 'box') then boxes + p_delta
        else boxes
      end,
      quantity = quantity + p_delta
  where id = p_id
  returning quantity into new_qty;
  if not found then
    raise exception 'bangle not found';
  end if;
  if new_qty < 0 then
    raise exception 'insufficient stock';
  end if;
end;
$$;

create or replace function public.adjust_stock_units(
  p_id uuid,
  p_sets_delta int,
  p_boxes_delta int
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.bangles
  set sets = sets + p_sets_delta,
      boxes = boxes + p_boxes_delta,
      quantity = sets + p_sets_delta + boxes + p_boxes_delta
  where id = p_id
    and sets + p_sets_delta >= 0
    and boxes + p_boxes_delta >= 0;

  if not found then
    if exists (select 1 from public.bangles where id = p_id) then
      raise exception 'insufficient stock';
    end if;
    raise exception 'bangle not found';
  end if;
end;
$$;

-- Storage bucket
insert into storage.buckets (id, name, public)
values ('bangle-images','bangle-images', false)
on conflict (id) do nothing;

create policy "bangle_images_read" on storage.objects
for select using (bucket_id = 'bangle-images' and auth.uid() is not null);
create policy "bangle_images_upload" on storage.objects
for insert with check (bucket_id = 'bangle-images' and auth.uid() is not null);
create policy "bangle_images_delete" on storage.objects
for delete using (bucket_id = 'bangle-images' and public.is_admin());

-- ============================================================
-- After creating the admin user in the dashboard, run:
-- insert into public.profiles (id, username, role)
-- values ('<ADMIN_USER_UUID>', 'admin', 'admin');
-- ============================================================
