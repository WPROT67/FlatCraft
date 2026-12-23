create table if not exists public.flatcraft_rooms (
  room_code text primary key,
  created_at timestamptz not null default now()
);
alter table public.flatcraft_rooms enable row level security;
revoke all on public.flatcraft_rooms from anon, authenticated;

create or replace function public.list_flatcraft_rooms()
returns table(room_code text, created_at timestamptz)
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  delete from public.flatcraft_rooms as room_row where room_row.created_at < now() - interval '12 hours';
  return query select r.room_code, r.created_at from public.flatcraft_rooms r order by r.created_at desc;
end;
$$;

create or replace function public.create_flatcraft_room()
returns table(room_code text, created_at timestamptz)
language plpgsql security definer set search_path = public, pg_temp
as $$
declare new_code text; tries integer := 0;
begin
  perform pg_advisory_xact_lock(hashtext('flatcraft-room-limit'));
  delete from public.flatcraft_rooms as room_row where room_row.created_at < now() - interval '12 hours';
  if (select count(*) from public.flatcraft_rooms) >= 5 then raise exception 'ROOM_LIMIT_REACHED'; end if;
  loop
    new_code := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6));
    begin
      insert into public.flatcraft_rooms(room_code) values (new_code);
      exit;
    exception when unique_violation then
      tries := tries + 1;
      if tries >= 8 then raise exception 'ROOM_CODE_GENERATION_FAILED'; end if;
    end;
  end loop;
  return query select r.room_code, r.created_at from public.flatcraft_rooms r where r.room_code = new_code;
end;
$$;

revoke all on function public.list_flatcraft_rooms() from public;
revoke all on function public.create_flatcraft_room() from public;
grant execute on function public.list_flatcraft_rooms() to anon, authenticated;
grant execute on function public.create_flatcraft_room() to anon, authenticated;

-- Отдельные блоки для каждой комнаты.
create table if not exists public.flatcraft_room_blocks (
  room_code text not null references public.flatcraft_rooms(room_code) on delete cascade,
  x integer not null check (x >= 0 and x < 180),
  y integer not null check (y >= 0 and y < 60),
  block_id integer not null check (block_id >= 0 and block_id < 24),
  updated_at timestamptz not null default now(),
  primary key (room_code, x, y)
);
alter table public.flatcraft_room_blocks enable row level security;
revoke all on public.flatcraft_room_blocks from anon, authenticated;

create or replace function public.get_flatcraft_room_blocks(p_room_code text)
returns table(x integer, y integer, block_id integer)
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if not exists (select 1 from public.flatcraft_rooms r where r.room_code = upper(p_room_code)) then
    raise exception 'ROOM_NOT_FOUND';
  end if;
  return query
    select b.x, b.y, b.block_id
    from public.flatcraft_room_blocks b
    where b.room_code = upper(p_room_code);
end;
$$;

create or replace function public.set_flatcraft_room_block(
  p_room_code text, p_x integer, p_y integer, p_block_id integer
)
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if p_x < 0 or p_x >= 180 or p_y < 0 or p_y >= 60 then
    raise exception 'INVALID_BLOCK_COORDINATES';
  end if;
  if p_block_id is not null and (p_block_id < 0 or p_block_id >= 24) then
    raise exception 'INVALID_BLOCK_ID';
  end if;
  if not exists (select 1 from public.flatcraft_rooms r where r.room_code = upper(p_room_code)) then
    raise exception 'ROOM_NOT_FOUND';
  end if;
  if p_block_id is null then
    delete from public.flatcraft_room_blocks b where b.room_code = upper(p_room_code) and b.x = p_x and b.y = p_y;
  else
    insert into public.flatcraft_room_blocks(room_code, x, y, block_id, updated_at)
    values (upper(p_room_code), p_x, p_y, p_block_id, now())
    on conflict (room_code, x, y)
    do update set block_id = excluded.block_id, updated_at = now();
  end if;
end;
$$;

revoke all on function public.get_flatcraft_room_blocks(text) from public;
revoke all on function public.set_flatcraft_room_block(text, integer, integer, integer) from public;
grant execute on function public.get_flatcraft_room_blocks(text) to anon, authenticated;
grant execute on function public.set_flatcraft_room_block(text, integer, integer, integer) to anon, authenticated;
