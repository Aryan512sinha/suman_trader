alter table public.profiles add column if not exists disabled boolean not null default false;

create or replace function public.is_active_account()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles
    where id = auth.uid() and not coalesce(disabled, false) and deleted_at is null);
$$;

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles
    where id = auth.uid() and role = 'admin' and not coalesce(disabled, false)
      and deleted_at is null);
$$;

revoke execute on function public.is_active_account() from public, anon;
grant execute on function public.is_active_account() to authenticated;
-- is_admin is already used in policies applicable to anon, where it returns false.

-- A restrictive policy also covers permissive policies created by older deployments.
do $$
declare table_name text;
begin
  foreach table_name in array array['bangles','box_inventory','shop_profile','bills',
                                    'bill_items','payments','wholesalers'] loop
    execute format('drop policy if exists active_account on public.%I', table_name);
    execute format('create policy active_account on public.%I as restrictive for all to authenticated using ((select public.is_active_account())) with check ((select public.is_active_account()))',table_name);
  end loop;
end;
$$;

drop policy if exists active_bangle_image_account on storage.objects;
create policy active_bangle_image_account on storage.objects as restrictive for all to authenticated
  using (bucket_id <> 'bangle-images' or (select public.is_active_account()))
  with check (bucket_id <> 'bangle-images' or (select public.is_active_account()));

create or replace function public.protect_bangle_quantities()
returns trigger language plpgsql set search_path = '' as $$
begin
  if auth.uid() is not null and not public.is_admin()
    and (new.sets < old.sets or new.boxes < old.boxes or new.quantity < old.quantity) then
    raise exception using errcode = '42501', message = 'Only administrators can deduct stock';
  end if;
  return new;
end;
$$;

drop trigger if exists protect_bangle_quantities on public.bangles;
create trigger protect_bangle_quantities before update on public.bangles
  for each row execute function public.protect_bangle_quantities();

create or replace function public.protect_box_counts()
returns trigger language plpgsql set search_path = '' as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    if TG_OP = 'DELETE' then
      raise exception using errcode = '42501', message = 'Only administrators can remove box inventory';
    end if;
    if new.sealed_boxes < old.sealed_boxes or new.open_boxes is distinct from old.open_boxes
      or new.bangle_id is distinct from old.bangle_id then
      raise exception using errcode = '42501', message = 'Only administrators can deduct boxed stock';
    end if;
  end if;
  if TG_OP = 'DELETE' then return old; end if;
  return new;
end;
$$;

drop trigger if exists protect_box_counts on public.box_inventory;
create trigger protect_box_counts before update or delete on public.box_inventory
  for each row execute function public.protect_box_counts();

create or replace function public.adjust_stock(p_id uuid, p_delta int)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare new_qty int;
begin
  if not public.is_active_account() or ((p_delta < 0) and not public.is_admin()) then
    raise exception using errcode = '42501', message = 'Only administrators can deduct stock';
  end if;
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
  if not public.is_active_account() or ((p_sets_delta < 0 or p_boxes_delta < 0) and not public.is_admin()) then
    raise exception using errcode = '42501', message = 'Only administrators can deduct stock';
  end if;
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

create or replace function public.sell_box_stock(
  p_operation_id uuid,
  p_bangle_id uuid,
  p_mode text,
  p_color text,
  p_size text,
  p_quantity integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_box box_inventory%rowtype;
  v_open jsonb;
  v_contents jsonb;
  v_box_item jsonb;
  v_index integer;
  v_sets_delta integer := 0;
  v_boxes_delta integer := 0;
  v_i integer;
  v_entry jsonb;
  v_remaining integer;
begin
  if not public.is_admin() then
    raise exception using errcode = '42501', message = 'Only administrators can sell boxed stock';
  end if;
  if auth.uid() is null or p_operation_id is null or p_quantity < 1
     or p_mode is null or p_mode not in ('loose', 'box') then
    raise exception 'invalid box sale';
  end if;

  insert into public.box_sale_receipts(operation_id)
    values (p_operation_id)
    on conflict (operation_id) do nothing;
  if not found then
    return (select jsonb_build_object(
      'sealed_boxes', sealed_boxes,
      'open_boxes', open_boxes
    ) from public.box_inventory where bangle_id = p_bangle_id);
  end if;

  select * into v_box
    from public.box_inventory
    where bangle_id = p_bangle_id
    for update;
  if not found then raise exception 'box inventory not found'; end if;
  if not v_box.configured then raise exception 'box recipe is not configured'; end if;

  v_open := v_box.open_boxes;
  if p_mode = 'box' then
    if p_quantity > v_box.sealed_boxes then
      raise exception 'insufficient sealed boxes';
    end if;
    v_boxes_delta := -p_quantity;
    select -p_quantity * coalesce(sum((item->>'sets_per_box')::integer), 0)
      into v_sets_delta
      from jsonb_array_elements(v_box.recipe) item;
    update public.box_inventory
      set sealed_boxes = sealed_boxes - p_quantity, updated_at = now()
      where id = v_box.id;
  else
    if p_color is null or p_size is null then raise exception 'variant required'; end if;
    for v_i in 1..p_quantity loop
      select (box.ordinality - 1)::integer into v_index
      from jsonb_array_elements(v_open) with ordinality as box(value, ordinality)
      where exists (
        select 1 from jsonb_array_elements(box.value->'contents') content
        where content->>'color' = p_color and content->>'size' = p_size
          and (content->>'sets_left')::integer > 0
      )
      order by box.ordinality
      limit 1;

      if v_index is null then
        if v_box.sealed_boxes + v_boxes_delta < 1 then
          raise exception 'no matching set in open or sealed boxes';
        end if;
        v_contents := '[]'::jsonb;
        for v_entry in select value from jsonb_array_elements(v_box.recipe)
        loop
          v_contents := v_contents || jsonb_build_array(jsonb_build_object(
            'color', v_entry->>'color',
            'size', v_entry->>'size',
            'sets_left', (v_entry->>'sets_per_box')::integer
          ));
        end loop;
        v_box_item := jsonb_build_object('id', gen_random_uuid(), 'contents', v_contents);
        v_open := v_open || jsonb_build_array(v_box_item);
        v_boxes_delta := v_boxes_delta - 1;
        v_index := jsonb_array_length(v_open) - 1;
      end if;

      v_box_item := v_open->v_index;
      v_contents := '[]'::jsonb;
      for v_entry in select value from jsonb_array_elements(v_box_item->'contents')
      loop
        v_remaining := (v_entry->>'sets_left')::integer;
        if v_entry->>'color' = p_color and v_entry->>'size' = p_size and v_remaining > 0 then
          v_remaining := v_remaining - 1;
          v_sets_delta := v_sets_delta - 1;
        end if;
        v_contents := v_contents || jsonb_build_array(
          jsonb_set(v_entry, '{sets_left}', to_jsonb(v_remaining))
        );
      end loop;
      v_open := jsonb_set(v_open, array[v_index::text, 'contents'], v_contents);
    end loop;
    update public.box_inventory
      set sealed_boxes = sealed_boxes + v_boxes_delta,
          open_boxes = v_open,
          updated_at = now()
      where id = v_box.id;
  end if;

  update public.bangles
    set boxes = boxes + v_boxes_delta,
        sets = sets + v_sets_delta,
        quantity = quantity + v_boxes_delta + v_sets_delta,
        updated_at = now()
    where id = p_bangle_id
      and boxes + v_boxes_delta >= 0
      and sets + v_sets_delta >= 0;
  if not found then raise exception 'insufficient box stock'; end if;
  return jsonb_build_object(
    'sealed_boxes', v_box.sealed_boxes + v_boxes_delta,
    'open_boxes', v_open,
    'sets_delta', v_sets_delta
  );
end;
$$;

revoke all on function public.sell_box_stock(uuid, uuid, text, text, text, integer) from public;
grant execute on function public.sell_box_stock(uuid, uuid, text, text, text, integer) to authenticated;

revoke execute on function public.adjust_stock(uuid, integer) from public, anon;
grant execute on function public.adjust_stock(uuid, integer) to authenticated;
revoke execute on function public.adjust_stock_units(uuid, integer, integer) from public, anon;
grant execute on function public.adjust_stock_units(uuid, integer, integer) to authenticated;
