alter table public.supplier_purchases
  add column if not exists supplier_key text;

notify pgrst, 'reload schema';
