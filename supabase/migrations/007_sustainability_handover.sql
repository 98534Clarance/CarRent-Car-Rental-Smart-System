alter table public.handovers
  add column if not exists odometer_unit text not null default 'km'
    check (odometer_unit = 'km'),
  add column if not exists fuel_used_liters numeric(8, 2)
    check (fuel_used_liters is null or fuel_used_liters >= 0),
  add column if not exists runner_signature text,
  add column if not exists customer_signature text,
  add column if not exists signed_at timestamptz;

alter table public.handovers
  add constraint handovers_electronic_signoff_required
  check (
    runner_signature is not null
    and customer_signature is not null
    and signed_at is not null
    and customer_acknowledged
  ) not valid;

create or replace view public.owner_vehicle_fuel_efficiency
with (security_invoker = true)
as
select
  vehicle.id as vehicle_id,
  vehicle.plate_number,
  sum(return_log.fuel_used_liters)::numeric(12, 2) as fuel_used_liters,
  sum(return_log.odometer_reading - pickup_log.odometer_reading)::numeric(14, 2)
    as distance_km,
  round(
    sum(return_log.fuel_used_liters)
      / nullif(sum(return_log.odometer_reading - pickup_log.odometer_reading), 0),
    3
  ) as liters_per_km
from public.vehicles vehicle
join public.bookings booking on booking.vehicle_id = vehicle.id
join public.handovers pickup_log
  on pickup_log.booking_id = booking.id and pickup_log.type = 'pickup'
join public.handovers return_log
  on return_log.booking_id = booking.id and return_log.type = 'return'
where return_log.fuel_used_liters is not null
  and return_log.odometer_reading > pickup_log.odometer_reading
group by vehicle.id, vehicle.plate_number;

revoke all on public.owner_vehicle_fuel_efficiency from public, anon;
grant select on public.owner_vehicle_fuel_efficiency to authenticated;
