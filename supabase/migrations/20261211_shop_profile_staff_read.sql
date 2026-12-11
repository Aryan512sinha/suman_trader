drop policy if exists shop_profile_authenticated_read on public.shop_profile;
create policy shop_profile_authenticated_read on public.shop_profile
  for select using (auth.uid() is not null);
