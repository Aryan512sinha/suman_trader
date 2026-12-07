alter table public.bangles
  add column if not exists sets integer not null default 0,
  add column if not exists boxes integer not null default 0;

update public.bangles
set sets = case when lower(coalesce(unit, '')) = 'set' then quantity else 0 end,
    boxes = case when lower(coalesce(unit, '')) in ('packet', 'box') then quantity else 0 end
where sets = 0 and boxes = 0 and quantity > 0;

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
