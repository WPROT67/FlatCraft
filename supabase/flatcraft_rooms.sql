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
