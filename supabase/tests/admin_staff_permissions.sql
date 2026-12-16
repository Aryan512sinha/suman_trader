-- Run against an isolated database with schema.sql and the migrations applied.
begin;

insert into auth.users (id) values
  ('10000000-0000-0000-0000-000000000001'),
  ('10000000-0000-0000-0000-000000000002');
insert into public.profiles (id, username, role) values
  ('10000000-0000-0000-0000-000000000001', 'policy-test-admin', 'admin'),
  ('10000000-0000-0000-0000-000000000002', 'policy-test-staff', 'staff');
insert into public.wholesalers (id, name, opening_due)
  values ('20000000-0000-0000-0000-000000000001', 'Policy test', 10);
insert into public.bangles (id, quantity, sets)
  values ('30000000-0000-0000-0000-000000000001', 5, 5);
insert into public.bills (id, customer_type)
  values ('40000000-0000-0000-0000-000000000001', 'retail');

set local role authenticated;
select set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000001', true);
do $$
begin
  update public.wholesalers set phone = '1234567890'
    where id = '20000000-0000-0000-0000-000000000001';
  if not found then raise exception 'Admin could not edit the wholesaler phone'; end if;
  begin
    update public.wholesalers set opening_due = 0
      where id = '20000000-0000-0000-0000-000000000001';
    raise exception 'Admin changed a locked opening balance';
  exception when insufficient_privilege then null;
  end;
end;
$$;

select set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000002', true);
do $$
declare customer text;
begin
  foreach customer in array array['retail', 'wholesaler'] loop
    begin
      insert into public.bills (customer_type) values (customer);
      raise exception 'Staff created a % bill', customer;
    exception when insufficient_privilege then null;
    end;
  end loop;
  begin
    insert into public.bill_items (bill_id)
      values ('40000000-0000-0000-0000-000000000001');
    raise exception 'Staff created a bill item';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.adjust_stock_units('30000000-0000-0000-0000-000000000001', -1, 0);
    raise exception 'Staff deducted stock';
  exception when insufficient_privilege then null;
  end;
  perform public.adjust_stock_units('30000000-0000-0000-0000-000000000001', 1, 0);
end;
$$;

reset role;
update public.profiles set disabled = true
  where id = '10000000-0000-0000-0000-000000000002';
set local role authenticated;
do $$
begin
  if public.is_active_account() or exists (select 1 from public.bangles) then
    raise exception 'Disabled staff retained stock access';
  end if;
end;
$$;
rollback;
