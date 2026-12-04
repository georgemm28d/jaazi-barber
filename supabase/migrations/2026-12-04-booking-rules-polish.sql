-- =========================================================
-- 2026-12-04 — Consistencia en cancelación, teléfono y segundos
-- ---------------------------------------------------------
-- - cancel_booking: impide cancelar citas ya iniciadas el mismo día
--   y exige teléfono de 10-15 dígitos (igual que lookup_bookings).
-- - create_booking y reschedule_booking: exigen teléfono de 10-15
--   dígitos y rechazan horas con segundos distintos de :00.
--
-- Ejecutar en Supabase → SQL Editor. Idempotente.
-- =========================================================

begin;

create or replace function public.create_booking(
  p_service_id text,
  p_date       date,
  p_time       time,
  p_name       text,
  p_phone      text,
  p_email      text default null,
  p_notes      text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  s        public.services%rowtype;
  v_start  integer;
  v_end    integer;
  v_phone  text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  v_name   text := btrim(coalesce(p_name, ''));
  v_code   text;
  v_id     uuid;
  v_today  date := (now() at time zone 'America/Bogota')::date;
  v_now    time := (now() at time zone 'America/Bogota')::time;
begin
  select * into s from public.services where id = p_service_id and active;
  if not found then
    raise exception 'service_not_found';
  end if;

  if length(v_name) < 2 then
    raise exception 'invalid_name';
  end if;
  if length(v_phone) < 10 or length(v_phone) > 15 then
    raise exception 'invalid_phone';
  end if;
  if p_date is null or p_time is null or p_date < v_today then
    raise exception 'invalid_slot';
  end if;
  if p_date = v_today and p_time <= v_now then
    raise exception 'invalid_slot';
  end if;

  v_start := extract(hour from p_time)::int * 60 + extract(minute from p_time)::int;
  v_end := v_start + s.duration;
  if v_start % 30 <> 0 or extract(second from p_time) <> 0 then
    raise exception 'invalid_slot';
  end if;
  if v_start < public.shop_open_minutes(p_date)
     or v_start > public.shop_close_minutes(p_date) then
    raise exception 'outside_hours';
  end if;

  if p_date = v_today
     and v_start < (extract(hour from v_now)::int * 60 + extract(minute from v_now)::int + 60) then
    raise exception 'too_soon';
  end if;

  perform pg_advisory_xact_lock(hashtext('jaazi:' || p_date::text));

  if exists (
    select 1 from public.bookings b
     where b.date = p_date
       and b.status = 'confirmed'
       and v_start < (extract(hour from b.time)::int * 60 + extract(minute from b.time)::int + b.duration)
       and (extract(hour from b.time)::int * 60 + extract(minute from b.time)::int) < v_end
  ) then
    raise exception 'slot_taken';
  end if;

  if exists (
    select 1 from public.blocks k
     where k.date = p_date
       and v_start < (extract(hour from k.end_time)::int * 60 + extract(minute from k.end_time)::int)
       and (extract(hour from k.start_time)::int * 60 + extract(minute from k.start_time)::int) < v_end
  ) then
    raise exception 'slot_taken';
  end if;

  loop
    v_code := public.generate_code();
    exit when not exists (select 1 from public.bookings where code = v_code);
  end loop;

  insert into public.bookings (
    code, service_id, service_name, price, duration, date, time, name, phone, email, notes, status
  ) values (
    v_code, s.id, s.name, s.price, s.duration, p_date, p_time, v_name, v_phone,
    nullif(btrim(coalesce(p_email, '')), ''),
    nullif(btrim(coalesce(p_notes, '')), ''),
    'confirmed'
  ) returning id into v_id;

  return jsonb_build_object(
    'id', v_id,
    'code', v_code,
    'serviceId', s.id,
    'serviceName', s.name,
    'price', s.price,
    'duration', s.duration,
    'date', p_date,
    'time', to_char(p_time, 'HH24:MI'),
    'status', 'confirmed'
  );
end;
$$;

create or replace function public.cancel_booking(p_code text, p_phone text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  digits  text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  v_today date := (now() at time zone 'America/Bogota')::date;
  v_now   time := (now() at time zone 'America/Bogota')::time;
begin
  if length(digits) < 10 or length(digits) > 15 then
    return false;
  end if;

  update public.bookings b
     set status = 'cancelled',
         cancelled_at = now(),
         updated_at = now()
   where upper(b.code) = upper(btrim(coalesce(p_code, '')))
     and (b.phone = digits or right(b.phone, 10) = right(digits, 10))
     and b.status = 'confirmed'
     and (b.date > v_today or (b.date = v_today and b.time > v_now));

  return found;
end;
$$;

create or replace function public.reschedule_booking(
  p_code  text,
  p_phone text,
  p_date  date,
  p_time  time
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  b       public.bookings%rowtype;
  v_code  text := upper(btrim(coalesce(p_code, '')));
  v_phone text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  v_start integer;
  v_end   integer;
  v_today date := (now() at time zone 'America/Bogota')::date;
  v_now   time := (now() at time zone 'America/Bogota')::time;
begin
  if v_code !~ '^JZ-[A-Z0-9]{4,8}$' or length(v_phone) < 10 or length(v_phone) > 15 then
    raise exception 'booking_not_found';
  end if;

  select * into b
    from public.bookings
   where upper(code) = v_code
     and (phone = v_phone or right(phone, 10) = right(v_phone, 10))
     and status = 'confirmed'
   for update;

  if not found then
    raise exception 'booking_not_found';
  end if;

  if b.date < v_today or (b.date = v_today and b.time <= v_now) then
    raise exception 'invalid_slot';
  end if;

  if p_date is null or p_time is null or p_date < v_today then
    raise exception 'invalid_slot';
  end if;
  if p_date = v_today and p_time <= v_now then
    raise exception 'invalid_slot';
  end if;

  v_start := extract(hour from p_time)::int * 60 + extract(minute from p_time)::int;
  v_end := v_start + b.duration;
  if v_start % 30 <> 0 or extract(second from p_time) <> 0 then
    raise exception 'invalid_slot';
  end if;
  if v_start < public.shop_open_minutes(p_date)
     or v_start > public.shop_close_minutes(p_date) then
    raise exception 'outside_hours';
  end if;

  if p_date = b.date and p_time = b.time then
    return jsonb_build_object(
      'id', b.id,
      'code', b.code,
      'serviceId', b.service_id,
      'serviceName', b.service_name,
      'price', b.price,
      'duration', b.duration,
      'date', b.date,
      'time', to_char(b.time, 'HH24:MI'),
      'name', b.name,
      'phone', b.phone,
      'email', b.email,
      'notes', b.notes,
      'status', b.status,
      'created_at', b.created_at
    );
  end if;

  if p_date = v_today
     and v_start < (extract(hour from v_now)::int * 60 + extract(minute from v_now)::int + 60) then
    raise exception 'too_soon';
  end if;

  perform pg_advisory_xact_lock(hashtext('jaazi:' || p_date::text));

  if exists (
    select 1 from public.bookings o
     where o.date = p_date
       and o.status = 'confirmed'
       and o.id <> b.id
       and v_start < (extract(hour from o.time)::int * 60 + extract(minute from o.time)::int + o.duration)
       and (extract(hour from o.time)::int * 60 + extract(minute from o.time)::int) < v_end
  ) then
    raise exception 'slot_taken';
  end if;

  if exists (
    select 1 from public.blocks k
     where k.date = p_date
       and v_start < (extract(hour from k.end_time)::int * 60 + extract(minute from k.end_time)::int)
       and (extract(hour from k.start_time)::int * 60 + extract(minute from k.start_time)::int) < v_end
  ) then
    raise exception 'slot_taken';
  end if;

  update public.bookings
     set date = p_date,
         time = p_time,
         updated_at = now()
   where id = b.id;

  return jsonb_build_object(
    'id', b.id,
    'code', b.code,
    'serviceId', b.service_id,
    'serviceName', b.service_name,
    'price', b.price,
    'duration', b.duration,
    'date', p_date,
    'time', to_char(p_time, 'HH24:MI'),
    'name', b.name,
    'phone', b.phone,
    'email', b.email,
    'notes', b.notes,
    'status', b.status,
    'created_at', b.created_at
  );
end;
$$;

revoke all on function public.create_booking(text, date, time, text, text, text, text) from public;
revoke all on function public.cancel_booking(text, text) from public;
revoke all on function public.reschedule_booking(text, text, date, time) from public;
grant execute on function public.create_booking(text, date, time, text, text, text, text) to anon, authenticated;
grant execute on function public.cancel_booking(text, text) to anon, authenticated;
grant execute on function public.reschedule_booking(text, text, date, time) to anon, authenticated;

notify pgrst, 'reload schema';

commit;
