begin;

select plan(38);

insert into auth.users (
  id,
  aud,
  role,
  email,
  encrypted_password,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data
)
values
  (
    '10000000-0000-0000-0000-000000000001',
    'authenticated',
    'authenticated',
    'owner-rls-test@example.com',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}'
  ),
  (
    '10000000-0000-0000-0000-000000000002',
    'authenticated',
    'authenticated',
    'runner-rls-test@example.com',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}'
  ),
  (
    '10000000-0000-0000-0000-000000000003',
    'authenticated',
    'authenticated',
    'other-runner-rls-test@example.com',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}'
  ),
  (
    '10000000-0000-0000-0000-000000000004',
    'authenticated',
    'authenticated',
    'inactive-runner-rls-test@example.com',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}'
  );

insert into public.users (id, full_name, email, role, is_active)
values
  (
    '10000000-0000-0000-0000-000000000001',
    'RLS Owner',
    'owner-rls-test@example.com',
    'owner',
    true
  ),
  (
    '10000000-0000-0000-0000-000000000002',
    'Assigned Runner',
    'runner-rls-test@example.com',
    'runner',
    true
  ),
  (
    '10000000-0000-0000-0000-000000000003',
    'Other Runner',
    'other-runner-rls-test@example.com',
    'runner',
    true
  ),
  (
    '10000000-0000-0000-0000-000000000004',
    'Inactive Runner',
    'inactive-runner-rls-test@example.com',
    'runner',
    false
  );

insert into public.customers (
  id,
  full_name,
  ic_or_passport,
  license_number,
  license_expiry,
  phone,
  address
)
values (
  '20000000-0000-0000-0000-000000000001',
  'Schedule Customer',
  'TEST-IC-0001',
  'TEST-LIC-0001',
  date '2030-01-01',
  '+60123456789',
  'Confidential test address'
);

insert into public.vehicles (
  id,
  plate_number,
  brand,
  model,
  year,
  daily_rate,
  current_mileage,
  status
)
values (
  '30000000-0000-0000-0000-000000000001',
  'RLS 0001',
  'Test',
  'Vehicle',
  2025,
  125.00,
  1000,
  'available'
);

insert into public.bookings (
  id,
  customer_id,
  vehicle_id,
  assigned_runner_id,
  pickup_datetime,
  return_datetime,
  total_price,
  deposit_amount,
  status
)
values
  (
    '40000000-0000-0000-0000-000000000001',
    '20000000-0000-0000-0000-000000000001',
    '30000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000002',
    now() + interval '1 day',
    now() + interval '2 days',
    125.00,
    500.00,
    'confirmed'
  ),
  (
    '40000000-0000-0000-0000-000000000002',
    '20000000-0000-0000-0000-000000000001',
    '30000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000003',
    now() + interval '3 days',
    now() + interval '5 days',
    250.00,
    750.00,
    'confirmed'
  );

insert into public.handovers (
  id,
  booking_id,
  runner_id,
  type,
  odometer_reading,
  fuel_level_percent,
  runner_signature,
  customer_signature,
  signed_at,
  customer_acknowledged
)
values
  (
    '50000000-0000-0000-0000-000000000001',
    '40000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000002',
    'pickup',
    1000,
    80,
    'runner-signature-test',
    'customer-signature-test',
    now(),
    true
  ),
  (
    '50000000-0000-0000-0000-000000000002',
    '40000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000003',
    'pickup',
    1000,
    80,
    'runner-signature-test',
    'customer-signature-test',
    now(),
    true
  );

-- Anonymous access is denied at the row and view privilege boundaries.
set local role anon;
select set_config('request.jwt.claim.sub', '', true);
select is((select count(*)::integer from public.users), 0, 'anonymous cannot read user profiles');
select is((select count(*)::integer from public.customers), 0, 'anonymous cannot read customers');
select is((select count(*)::integer from public.vehicles), 0, 'anonymous cannot read vehicles');
select is((select count(*)::integer from public.bookings), 0, 'anonymous cannot read bookings');
select is((select count(*)::integer from public.handovers), 0, 'anonymous cannot read handovers');
select ok(not has_table_privilege('anon', 'public.runner_vehicles', 'select'), 'anonymous cannot query the Runner vehicle view');
select ok(not has_table_privilege('anon', 'public.runner_booking_schedule', 'select'), 'anonymous cannot query the Runner schedule view');
select throws_ok(
  $$insert into public.customers (full_name, ic_or_passport, license_number, license_expiry, phone) values ('Anonymous', 'TEST-ANON', 'TEST-ANON-LIC', date '2030-01-01', '+60120000000')$$,
  '42501',
  'new row violates row-level security policy for table "customers"',
  'anonymous cannot create customer records'
);

-- Inactive accounts fail both table policies and safe-view predicates.
reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-0000-0000-000000000004","role":"authenticated"}',
  true
);
set local role authenticated;
select is((select count(*)::integer from public.users), 0, 'inactive Runner cannot read own profile');
select is((select count(*)::integer from public.runner_vehicles), 0, 'inactive Runner cannot read the vehicle view');
select is((select count(*)::integer from public.runner_booking_schedule), 0, 'inactive Runner cannot read a schedule');

-- An active Runner gets only their profile, safe fleet and assigned schedule.
reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select is((select count(*)::integer from public.users), 1, 'Runner can read only own profile');
select is((select count(*)::integer from public.users where id = '10000000-0000-0000-0000-000000000001'), 0, 'Runner cannot read another profile');
select is((select count(*)::integer from public.customers), 0, 'Runner cannot read the customer table');
select is((select count(*)::integer from public.vehicles), 0, 'Runner cannot read the vehicle table');
select is((select count(*)::integer from public.bookings), 0, 'Runner cannot read the booking table');
select is((select count(*)::integer from public.runner_booking_schedule), 1, 'Runner sees only assigned schedule rows');
select is((select customer_name from public.runner_booking_schedule), 'Schedule Customer', 'schedule exposes customer name');
select ok(not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'runner_booking_schedule' and column_name in ('total_price', 'deposit_amount', 'ic_or_passport', 'license_number', 'address')), 'schedule omits financial and identifying fields');
select is((select count(*)::integer from public.runner_vehicles), 1, 'Runner can read the safe vehicle view');
select ok(not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'runner_vehicles' and column_name = 'daily_rate'), 'vehicle view omits rates');
select is((select count(*)::integer from public.handovers), 1, 'Runner sees only own handovers');
select throws_ok(
  $$update public.users set role = 'owner' where id = '10000000-0000-0000-0000-000000000002'$$,
  '42501',
  'new row violates row-level security policy for table "users"',
  'Runner cannot assign self the Owner role'
);
select throws_ok(
  $$update public.users set is_active = false where id = '10000000-0000-0000-0000-000000000002'$$,
  '42501',
  'new row violates row-level security policy for table "users"',
  'Runner cannot change their own active status'
);
with changed as (
  update public.vehicles set daily_rate = 1 returning 1
)
select is((select count(*)::integer from changed), 0, 'Runner cannot update vehicle fields');
with changed as (
  update public.bookings set total_price = 1 returning 1
)
select is((select count(*)::integer from changed), 0, 'Runner cannot update bookings');
select throws_ok(
  $$insert into public.bookings (customer_id, vehicle_id, pickup_datetime, return_datetime, total_price) values ('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', now() + interval '5 days', now() + interval '6 days', 100)$$,
  '42501',
  'new row violates row-level security policy for table "bookings"',
  'Runner cannot create bookings'
);
select lives_ok(
  $$insert into public.handovers (booking_id, runner_id, type, odometer_reading, fuel_level_percent, runner_signature, customer_signature, signed_at, customer_acknowledged) values ('40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', 'return', 1100, 60, 'runner-signature-test', 'customer-signature-test', now(), true)$$,
  'Runner can record a handover for an assigned booking'
);
select throws_ok(
  $$insert into public.handovers (booking_id, runner_id, type, odometer_reading, fuel_level_percent, runner_signature, customer_signature, signed_at, customer_acknowledged) values ('40000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', 'return', 1100, 60, 'runner-signature-test', 'customer-signature-test', now(), true)$$,
  '42501',
  'new row violates row-level security policy for table "handovers"',
  'Runner cannot record a handover for another Runner booking'
);
with changed as (
  update public.handovers set fuel_level_percent = 1 returning 1
)
select is((select count(*)::integer from changed), 0, 'Runner cannot edit a completed handover');
with changed as (
  delete from public.handovers returning 1
)
select is((select count(*)::integer from changed), 0, 'Runner cannot delete a completed handover');

-- Owners retain full access to protected business records.
reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select is((select count(*)::integer from public.users), 4, 'Owner can read all user profiles');
select is((select count(*)::integer from public.customers), 1, 'Owner can read customer records');
select is((select ic_or_passport from public.customers), 'TEST-IC-0001', 'Owner can read customer identifiers');
select is((select count(*)::integer from public.bookings), 2, 'Owner can read all bookings');
select is((select sum(total_price) from public.bookings), 375.00::numeric, 'Owner can read booking totals');
update public.vehicles set daily_rate = 130.00 where id = '30000000-0000-0000-0000-000000000001';
select is((select daily_rate from public.vehicles where id = '30000000-0000-0000-0000-000000000001'), 130.00::numeric, 'Owner can update vehicle rates');
select is((select count(*)::integer from public.handovers), 3, 'Owner can read every handover');

select * from finish();
rollback;
