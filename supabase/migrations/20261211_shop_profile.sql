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

alter table public.shop_profile enable row level security;

drop policy if exists shop_profile_admin_all on public.shop_profile;
create policy shop_profile_admin_all on public.shop_profile
  for all using (public.is_admin())
  with check (public.is_admin());

drop policy if exists shop_profile_authenticated_read on public.shop_profile;
create policy shop_profile_authenticated_read on public.shop_profile
  for select using (auth.uid() is not null);

grant select, insert, update, delete on public.shop_profile to authenticated;

drop trigger if exists trg_shop_profile_touch on public.shop_profile;
create trigger trg_shop_profile_touch
  before update on public.shop_profile
  for each row execute function public.touch_updated_at();

insert into public.shop_profile (id, shop_name, email)
values (1, 'SUMAN TRADERS', 'sumantrader12@gmail.com')
on conflict (id) do nothing;
