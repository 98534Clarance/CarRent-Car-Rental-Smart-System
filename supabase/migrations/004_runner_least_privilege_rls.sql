-- Narrow Runner access to their profile, assigned schedule and handovers.
-- Keep Owner access through the existing Owner RLS policies.

-- Runners may update their own basic profile, but cannot change their role or
-- reactivate/deactivate their own account.
drop policy if exists "Runners can view users" on public.users;
drop policy if exists "Runners can update own profile" on public.users;

create policy "Runners can view own active profile"
on public.users for select to authenticated
using (
  id = auth.uid()
  and public.get_my_role() = 'runner'
);

create policy "Runners can update own active profile"
on public.users for update to authenticated
using (
  id = auth.uid()
  and public.get_my_role() = 'runner'
)
with check (
  id = auth.uid()
  and role = 'runner'
  and is_active = true
);

-- Remove the broad Runner table access. Safe schedule views below expose only
-- fields needed for handover work.
drop policy if exists "Runners can view all vehicles" on public.vehicles;
drop policy if exists "Runners can update vehicle status and mileage"
  on public.vehicles;

drop policy if exists "Runners can view customers" on public.customers;
drop policy if exists "Runners can insert customers" on public.customers;
drop policy if exists "Runners can update customers" on public.customers;

drop policy if exists "Runners can view bookings" on public.bookings;
drop policy if exists "Runners can update assigned bookings" on public.bookings;

-- A security-definer helper lets a handover policy verify assignment without
-- granting Runner access to the protected bookings table or exposing an RPC.
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create or replace function private.runner_is_assigned_to_booking(
  p_booking_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select coalesce(public.get_my_role() = 'runner', false)
    and exists (
      select 1
      from public.bookings as booking
      where booking.id = p_booking_id
        and booking.assigned_runner_id = auth.uid()
    );
$$;

revoke all on function private.runner_is_assigned_to_booking(uuid)
  from public, anon;
grant execute on function private.runner_is_assigned_to_booking(uuid)
  to authenticated;

-- Views execute with their owner privileges. Their security-barrier
-- predicates are therefore the authorization boundary and must stay tied to
-- the active caller and assigned booking.
create or replace view public.runner_vehicles
with (security_barrier = true)
as
select
  vehicle.id,
  vehicle.plate_number,
  vehicle.brand,
  vehicle.model,
  vehicle.year,
  vehicle.color,
  vehicle.current_mileage,
  vehicle.status
from public.vehicles as vehicle
where public.get_my_role() = 'runner';

create or replace view public.runner_booking_schedule
with (security_barrier = true)
as
select
  booking.id as booking_id,
  vehicle.id as vehicle_id,
  vehicle.plate_number as vehicle_plate_number,
  vehicle.brand as vehicle_brand,
  vehicle.model as vehicle_model,
  customer.full_name as customer_name,
  booking.pickup_datetime,
  booking.return_datetime,
  booking.status
from public.bookings as booking
join public.vehicles as vehicle on vehicle.id = booking.vehicle_id
join public.customers as customer on customer.id = booking.customer_id
where public.get_my_role() = 'runner'
  and booking.assigned_runner_id = auth.uid();

revoke all on public.runner_vehicles, public.runner_booking_schedule
  from public, anon;
grant select on public.runner_vehicles, public.runner_booking_schedule
  to authenticated;

comment on view public.runner_vehicles is
  'Runner-safe fleet fields; excludes business rates and Owner-only vehicle data.';
comment on view public.runner_booking_schedule is
  'Assigned Runner schedule; excludes customer identifiers and booking finances.';

-- Runners can read their own handover history and create a handover only for
-- a booking assigned to their active account. Completed records are immutable
-- to Runners; Owners retain the existing full-access policy.
drop policy if exists "Runners can view handovers" on public.handovers;
drop policy if exists "Runners can update own handovers" on public.handovers;
drop policy if exists "Runners can insert own handovers" on public.handovers;

create policy "Runners can view own handovers"
on public.handovers for select to authenticated
using (
  runner_id = auth.uid()
  and public.get_my_role() = 'runner'
);

create policy "Runners can insert own assigned handovers"
on public.handovers for insert to authenticated
with check (
  runner_id = auth.uid()
  and public.get_my_role() = 'runner'
  and private.runner_is_assigned_to_booking(booking_id)
);
