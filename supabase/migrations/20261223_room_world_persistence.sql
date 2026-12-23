-- FlatCraft: per-room world persistence
-- Run this script once in Supabase SQL Editor.
-- It adds the RPCs already called by www/index.html.

create table if not exists public.flatcraft_room_blocks (
  room_code text not null,
  x integer not null check (x >= 0 and x < 180),
  y integer not null check (y >= 0 and y < 60),
  block_id integer not null check (block_id >= 0 and block_id < 24),
  updated_at timestamptz not null default now(),
  primary key (room_code, x, y)
);

create index if not exists flatcraft_room_blocks_room_code_idx
  on public.flatcraft_room_blocks (room_code);

alter table public.flatcraft_room_blocks enable row level security;

-- Remove stale block data for rooms that have already expired or been deleted.
delete from public.flatcraft_room_blocks b
where not exists (
  select 1
  from public.flatcraft_rooms r
  where r.room_code = b.room_code
);

create or replace function public.get_flatcraft_room_blocks(p_room_code text)
returns table (x integer, y integer, block_id integer)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not exists (
    select 1 from public.flatcraft_rooms
    where room_code = upper(regexp_replace(coalesce(p_room_code, ''), '[^A-Z0-9]', '', 'g'))
  ) then
    raise exception 'ROOM_NOT_FOUND';
  end if;

  return query
    select b.x, b.y, b.block_id
    from public.flatcraft_room_blocks b
    where b.room_code = upper(regexp_replace(coalesce(p_room_code, ''), '[^A-Z0-9]', '', 'g'));
end;
$$;

create or replace function public.set_flatcraft_room_block(
  p_room_code text,
  p_x integer,
  p_y integer,
  p_block_id integer
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  normalized_code text;
begin
  normalized_code := upper(regexp_replace(coalesce(p_room_code, ''), '[^A-Z0-9]', '', 'g'));

  if length(normalized_code) < 4 or length(normalized_code) > 8 then
    raise exception 'INVALID_ROOM_CODE';
  end if;

  if p_x is null or p_y is null or p_x < 0 or p_x >= 180 or p_y < 0 or p_y >= 60 then
    raise exception 'INVALID_BLOCK_COORDINATES';
  end if;

  if not exists (
    select 1 from public.flatcraft_rooms
    where room_code = normalized_code
  ) then
    raise exception 'ROOM_NOT_FOUND';
  end if;

  if p_block_id is null then
    delete from public.flatcraft_room_blocks
    where room_code = normalized_code and x = p_x and y = p_y;
  else
    if p_block_id < 0 or p_block_id >= 24 then
      raise exception 'INVALID_BLOCK_ID';
    end if;

    insert into public.flatcraft_room_blocks (room_code, x, y, block_id, updated_at)
    values (normalized_code, p_x, p_y, p_block_id, now())
    on conflict (room_code, x, y)
    do update set block_id = excluded.block_id, updated_at = now();
  end if;
end;
$$;

revoke all on function public.get_flatcraft_room_blocks(text) from public;
revoke all on function public.set_flatcraft_room_block(text, integer, integer, integer) from public;
grant execute on function public.get_flatcraft_room_blocks(text) to anon, authenticated;
grant execute on function public.set_flatcraft_room_block(text, integer, integer, integer) to anon, authenticated;
