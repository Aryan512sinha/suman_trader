alter table public.wholesalers
  add column if not exists collection_schedule jsonb
    check (collection_schedule is null or jsonb_typeof(collection_schedule) = 'object');

alter table public.payments
  add column if not exists collection_at timestamptz;

notify pgrst, 'reload schema';
