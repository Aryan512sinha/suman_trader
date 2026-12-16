-- Existing rows already carry opening balances; preserve them.
create or replace function public.protect_wholesaler_identity()
returns trigger language plpgsql set search_path = '' as $$
begin
  if (new.name, new.firm_name, new.gst_no, new.opening_due)
     is distinct from (old.name, old.firm_name, old.gst_no, old.opening_due) then
    raise exception using errcode = '42501', message = 'Wholesaler identity and opening balance are locked';
  end if;
  return new;
end;
$$;

drop trigger if exists protect_wholesaler_identity on public.wholesalers;
create trigger protect_wholesaler_identity before update on public.wholesalers
  for each row execute function public.protect_wholesaler_identity();
