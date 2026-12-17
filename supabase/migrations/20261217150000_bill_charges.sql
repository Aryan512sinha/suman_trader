-- Bill-only charges; product totals and payment ledger remain unchanged.
alter table public.bills
  add column if not exists transportation_charge numeric not null default 0 check (transportation_charge >= 0),
  add column if not exists packing_charge numeric not null default 0 check (packing_charge >= 0);
notify pgrst, 'reload schema';
