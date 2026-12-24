-- Add Owner-configured default deposits and server-enforced booking pricing.
alter table public.vehicles
  add column default_deposit_amount numeric(10, 2) not null default 0
  check (default_deposit_amount >= 0);

alter table public.bookings
  add column rental_days integer not null default 1
  check (rental_days >= 1);

update public.bookings as booking
set rental_days = greatest(
      1,
      ceil(extract(epoch from (booking.return_datetime - booking.pickup_datetime)) / 86400)::integer
    ),
    total_price = round(
      vehicle.daily_rate * greatest(
        1,
        ceil(extract(epoch from (booking.return_datetime - booking.pickup_datetime)) / 86400)::integer
      ),
      2
    )
from public.vehicles as vehicle
where vehicle.id = booking.vehicle_id;

-- Use a half-open range so one booking may end at the exact time the next
-- booking starts. GiST exclusion is concurrency-safe, unlike a client check.
create extension if not exists btree_gist with schema extensions;

alter table public.bookings
  add constraint bookings_no_overlapping_active_periods
  exclude using gist (
    vehicle_id with =,
    tstzrange(pickup_datetime, return_datetime, '[)') with &&
  ) where (status <> 'cancelled');

create or replace function public.apply_booking_pricing_and_vehicle_guard()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  vehicle_rate numeric(10, 2);
  vehicle_state public.vehicle_status;
begin
  select vehicle.daily_rate, vehicle.status
    into vehicle_rate, vehicle_state
    from public.vehicles as vehicle
    where vehicle.id = new.vehicle_id
    for share;

  if not found then
    raise foreign_key_violation using message = 'vehicle does not exist';
  end if;

  if vehicle_state in ('maintenance', 'retired') then
    raise check_violation using message = 'vehicle is not bookable';
  end if;

  if new.return_datetime <= new.pickup_datetime then
    raise check_violation using message = 'return time must be after pickup time';
  end if;

  new.rental_days := greatest(
    1,
    ceil(extract(epoch from (new.return_datetime - new.pickup_datetime)) / 86400)::integer
  );
  new.total_price := round(vehicle_rate * new.rental_days, 2);
  return new;
end;
$$;

revoke all on function public.apply_booking_pricing_and_vehicle_guard()
  from public, anon, authenticated;

drop trigger if exists booking_pricing_and_vehicle_guard on public.bookings;
create trigger booking_pricing_and_vehicle_guard
before insert or update of vehicle_id, pickup_datetime, return_datetime
on public.bookings
for each row
execute function public.apply_booking_pricing_and_vehicle_guard();
