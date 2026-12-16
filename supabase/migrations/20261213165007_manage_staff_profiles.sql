alter table public.profiles add column if not exists display_name text;

-- Bypassing RLS does not grant table privileges to the Edge Function.
grant select, insert, update on public.profiles to service_role;
revoke insert, update, delete on public.profiles from anon, authenticated;

-- Keep self-read for the login guard and admin read for inventory attribution.
drop policy if exists profiles_admin_all on public.profiles;
drop policy if exists profiles_admin_read on public.profiles;
create policy profiles_admin_read on public.profiles for select to authenticated
  using ((select public.is_admin()));
