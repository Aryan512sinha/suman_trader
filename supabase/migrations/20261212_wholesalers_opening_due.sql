alter table public.wholesalers add column if not exists opening_due numeric(12,2) not null default 0;
notify pgrst, 'reload schema';
