create table if not exists public.box_correction_receipts (
  operation_id uuid primary key,
  created_at timestamptz not null default now()
);

alter table public.box_correction_receipts enable row level security;
revoke all on public.box_correction_receipts from public, anon, authenticated;

create or replace function public.protect_bangle_quantities()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if auth.uid() is not null
     and current_user = 'authenticated'
     and not public.is_admin()
     and (new.sets < old.sets or new.boxes < old.boxes or new.quantity < old.quantity) then
    raise exception using errcode = '42501', message = 'Only administrators can deduct stock';
  end if;
  return new;
end;
$$;

create or replace function public.protect_box_counts()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if auth.uid() is not null
     and current_user = 'authenticated'
     and not public.is_admin() then
    if TG_OP = 'DELETE' then
      raise exception using errcode = '42501', message = 'Only administrators can remove box inventory';
    end if;
    if new.sealed_boxes < old.sealed_boxes
       or new.open_boxes is distinct from old.open_boxes
       or new.bangle_id is distinct from old.bangle_id then
      raise exception using errcode = '42501', message = 'Use the box correction action to remove boxed stock';
    end if;
  end if;
  if TG_OP = 'DELETE' then return old; end if;
  return new;
end;
$$;

create or replace function public.correct_box_stock(
  p_operation_id uuid,
  p_bangle_id uuid,
  p_action text,
  p_color text default null,
  p_size text default null,
  p_box_id uuid default null,
  p_open_sealed boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_box public.box_inventory%rowtype;
  v_open jsonb;
  v_contents jsonb;
  v_box_item jsonb;
  v_entry jsonb;
  v_index integer;
  v_remaining integer;
  v_variant_found boolean := false;
  v_sealed_delta integer := 0;
  v_sets_delta integer := 0;
  v_recipe_sets integer := 0;
begin
  if not public.is_active_account() then
    raise exception using errcode = '42501', message = 'Active staff sign-in required';
  end if;
  if p_operation_id is null or p_bangle_id is null or p_action is null
     or p_action not in ('add_set', 'remove_set', 'add_box', 'remove_box')
     or (p_action in ('add_set', 'remove_set')
         and (nullif(trim(p_color), '') is null or nullif(trim(p_size), '') is null))
     or (p_open_sealed and (p_action not in ('add_set', 'remove_set') or p_box_id is null)) then
    raise exception using errcode = '22023', message = 'Invalid box correction';
  end if;

  insert into public.box_correction_receipts(operation_id)
    values (p_operation_id)
    on conflict (operation_id) do nothing;
  if not found then
    return (
      select jsonb_build_object(
        'sealed_boxes', x.sealed_boxes,
        'open_boxes', x.open_boxes,
        'sets', b.sets,
        'boxes', b.boxes
      )
      from public.box_inventory x
      join public.bangles b on b.id = x.bangle_id
      where x.bangle_id = p_bangle_id
    );
  end if;

  select * into v_box
    from public.box_inventory
    where bangle_id = p_bangle_id
    for update;
  if not found then raise exception 'Box inventory not found'; end if;
  if not v_box.configured then raise exception 'Box recipe is not configured'; end if;

  select coalesce(sum((item->>'sets_per_box')::integer), 0)
    into v_recipe_sets
    from jsonb_array_elements(v_box.recipe) item;
  if v_recipe_sets < 1 then raise exception 'Box recipe is empty'; end if;

  v_open := v_box.open_boxes;
  if p_action in ('add_set', 'remove_set') then
    if not exists (
      select 1 from jsonb_array_elements(v_box.recipe) item
      where item->>'color' = trim(p_color) and item->>'size' = trim(p_size)
    ) then
      raise exception 'Colour and size are not in the box recipe';
    end if;

    if p_open_sealed then
      if v_box.sealed_boxes < 1 then raise exception 'No sealed box is available'; end if;
      if exists (
        select 1 from jsonb_array_elements(v_open) item
        where item->>'id' = p_box_id::text
      ) then
        raise exception 'Box correction target already exists';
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
      v_open := v_open || jsonb_build_array(jsonb_build_object(
        'id', p_box_id::text,
        'contents', v_contents
      ));
      v_sealed_delta := -1;
      v_index := jsonb_array_length(v_open) - 1;
    else
      select (item.ordinality - 1)::integer into v_index
      from jsonb_array_elements(v_open) with ordinality as item(value, ordinality)
      where item.value->>'id' = p_box_id::text
        and exists (
          select 1 from jsonb_array_elements(item.value->'contents') content
          where content->>'color' = trim(p_color)
            and content->>'size' = trim(p_size)
            and (p_action = 'add_set' or (content->>'sets_left')::integer > 0)
        )
      limit 1;
      if v_index is null then raise exception 'Correction target box changed'; end if;
    end if;

    v_box_item := v_open->v_index;
    v_contents := '[]'::jsonb;
    for v_entry in select value from jsonb_array_elements(v_box_item->'contents')
    loop
      v_remaining := (v_entry->>'sets_left')::integer;
      if v_entry->>'color' = trim(p_color) and v_entry->>'size' = trim(p_size) then
        v_variant_found := true;
        if p_action = 'add_set' then
          v_remaining := v_remaining + 1;
          v_sets_delta := 1;
        else
          if v_remaining < 1 then raise exception 'No matching set remains'; end if;
          v_remaining := v_remaining - 1;
          v_sets_delta := -1;
        end if;
      end if;
      v_contents := v_contents || jsonb_build_array(
        jsonb_set(v_entry, '{sets_left}', to_jsonb(v_remaining))
      );
    end loop;
    if not v_variant_found then raise exception 'Set is not in the selected box'; end if;
    v_open := jsonb_set(v_open, array[v_index::text, 'contents'], v_contents);
  elsif p_action = 'add_box' then
    v_sealed_delta := 1;
    v_sets_delta := v_recipe_sets;
  elsif p_box_id is not null then
    select (item.ordinality - 1)::integer into v_index
    from jsonb_array_elements(v_open) with ordinality as item(value, ordinality)
    where item.value->>'id' = p_box_id::text
    limit 1;
    if v_index is null then raise exception 'Open box to remove was not found'; end if;
    v_box_item := v_open->v_index;
    select coalesce(sum((item->>'sets_left')::integer), 0)
      into v_sets_delta
      from jsonb_array_elements(v_box_item->'contents') item;
    v_sets_delta := -v_sets_delta;
    v_open := v_open - v_index;
  else
    if v_box.sealed_boxes < 1 then raise exception 'No box is available to remove'; end if;
    v_sealed_delta := -1;
    v_sets_delta := -v_recipe_sets;
  end if;

  update public.bangles
    set sets = sets + v_sets_delta,
        boxes = boxes + v_sealed_delta,
        quantity = sets + v_sets_delta + boxes + v_sealed_delta,
        updated_at = now()
    where id = p_bangle_id
      and sets + v_sets_delta >= 0
      and boxes + v_sealed_delta >= 0;
  if not found then raise exception 'Correction would make stock negative'; end if;

  update public.box_inventory
    set sealed_boxes = sealed_boxes + v_sealed_delta,
        open_boxes = v_open,
        updated_at = now()
    where id = v_box.id;

  return jsonb_build_object(
    'sealed_boxes', v_box.sealed_boxes + v_sealed_delta,
    'open_boxes', v_open,
    'sets_delta', v_sets_delta
  );
end;
$$;

revoke all on function public.correct_box_stock(uuid, uuid, text, text, text, uuid, boolean)
  from public, anon;
grant execute on function public.correct_box_stock(uuid, uuid, text, text, text, uuid, boolean)
  to authenticated;

notify pgrst, 'reload schema';
