begin;

select plan(15);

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
    '60000000-0000-0000-0000-000000000001',
    'authenticated',
    'authenticated',
    'booking-owner@example.com',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}'
  ),
  (
    '60000000-0000-0000-0000-000000000002',
    'authenticated',
    'authenticated',
    'booking-runner@example.com',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}'
  );

insert into public.users (id, full_name, email, role, is_active)
values
  (
    '60000000-0000-0000-0000-000000000001',
    'Booking Owner',
    'booking-owner@example.com',
    'owner',
    true
  ),
  (
    '60000000-0000-0000-0000-000000000002',
    'Booking Runner',
    'booking-runner@example.com',
    'runner',
    true
  );

insert into public.customers (
  id,
  full_name,
  ic_or_passport,
  license_number,
  license_expiry,
  phone
)
values (
  '61000000-0000-0000-0000-000000000001',
  'Booking Test Customer',
  'BOOKING-IC-1',
  'BOOKING-LIC-1',
  date '2030-01-01',
  '+60123450001'
);

insert into public.vehicles (
  id,
  plate_number,
  brand,
  model,
  year,
  daily_rate,
  default_deposit_amount,
  status
)
values
  (
    '62000000-0000-0000-0000-000000000001',
    'BOOK 0001',
    'Test',
    'Car One',
    2025,
    100.00,
    200.00,
    'available'
  ),
  (
    '62000000-0000-0000-0000-000000000002',
    'BOOK 0002',
    'Test',
    'Car Two',
    2025,
    80.00,
    150.00,
    'available'
  ),
  (
    '62000000-0000-0000-0000-000000000003',
    'BOOK 0003',
    'Test',
    'Service Car',
    2025,
    90.00,
    0,
    'maintenance'
  );

-- Owner writes a deliberately incorrect total; the database derives the price
-- from the vehicle rate and rounds each rental period up to 24 hours.
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub":"60000000-0000-0000-0000-000000000001","role":"authenticated"}',
  true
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
values (
  '63000000-0000-0000-0000-000000000001',
  '61000000-0000-0000-0000-000000000001',
  '62000000-0000-0000-0000-000000000001',
  '60000000-0000-0000-0000-000000000002',
  timestamptz '2026-12-10 10:00:00+00',
  timestamptz '2026-12-13 10:00:00+00',
  999.00,
  200.00,
  'confirmed'
);

select is(
  (select rental_days from public.bookings where id = '63000000-0000-0000-0000-000000000001'),
  3,
  'three 24-hour periods produce three rental days'
);
select is(
  (select total_price from public.bookings where id = '63000000-0000-0000-0000-000000000001'),
  300.00::numeric,
  'database recalculates total from the vehicle daily rate'
);
select is(
  (select deposit_amount from public.bookings where id = '63000000-0000-0000-0000-000000000001'),
  200.00::numeric,
  'deposit is stored separately from the rental total'
);

select lives_ok(
  $$insert into public.bookings (customer_id, vehicle_id, pickup_datetime, return_datetime, total_price, deposit_amount, status) values ('61000000-0000-0000-0000-000000000001', '62000000-0000-0000-0000-000000000001', '2026-12-13 10:00:00+00', '2026-12-15 10:00:00+00', 0, 200, 'confirmed')$$,
  'adjacent bookings are allowed'
);
select throws_ok(
  $$insert into public.bookings (customer_id, vehicle_id, pickup_datetime, return_datetime, total_price, deposit_amount, status) values ('61000000-0000-0000-0000-000000000001', '62000000-0000-0000-0000-000000000001', '2026-12-11 10:00:00+00', '2026-12-12 10:00:00+00', 0, 200, 'confirmed')$$,
  '23P01',
  'conflicting key value violates exclusion constraint "bookings_no_overlapping_active_periods"',
  'overlapping bookings for the same vehicle are rejected'
);
select throws_ok(
  $$insert into public.bookings (customer_id, vehicle_id, pickup_datetime, return_datetime, total_price, deposit_amount, status) values ('61000000-0000-0000-0000-000000000001', '62000000-0000-0000-0000-000000000003', '2026-12-20 10:00:00+00', '2026-12-21 10:00:00+00', 0, 0, 'confirmed')$$,
  '23514',
  'vehicle is not bookable',
  'maintenance vehicles cannot be booked'
);
select lives_ok(
  $$insert into public.bookings (customer_id, vehicle_id, pickup_datetime, return_datetime, total_price, deposit_amount, status) values ('61000000-0000-0000-0000-000000000001', '62000000-0000-0000-0000-000000000002', '2026-12-20 10:00:00+00', '2026-12-21 10:00:01+00', 0, 150, 'confirmed')$$,
  'a rental longer than 24 hours can be saved'
);
select is(
  (select rental_days from public.bookings where vehicle_id = '62000000-0000-0000-0000-000000000002'),
  2,
  'a period over 24 hours rounds up to two rental days'
);
select lives_ok(
  $$insert into public.bookings (customer_id, vehicle_id, pickup_datetime, return_datetime, total_price, deposit_amount, status) values ('61000000-0000-0000-0000-000000000001', '62000000-0000-0000-0000-000000000002', '2026-12-22 10:00:00+00', '2026-12-22 12:00:00+00', 0, 150, 'confirmed')$$,
  'a valid rental shorter than 24 hours can be saved'
);
select is(
  (select rental_days from public.bookings where vehicle_id = '62000000-0000-0000-0000-000000000002' and pickup_datetime = '2026-12-22 10:00:00+00'),
  1,
  'a rental shorter than 24 hours has a one-day minimum'
);

-- Runner schedule data is limited to assigned safe view rows.
reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"60000000-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select is((select count(*)::integer from public.bookings), 0, 'Runner cannot read the protected booking table');
select is((select count(*)::integer from public.runner_booking_schedule), 1, 'Runner sees only assigned booking schedule rows');
select ok(
  not exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'runner_booking_schedule'
      and column_name in ('total_price', 'deposit_amount', 'ic_or_passport', 'license_number', 'address')
  ),
  'Runner schedule omits booking finances and customer identifiers'
);
select throws_ok(
  $$insert into public.bookings (customer_id, vehicle_id, pickup_datetime, return_datetime, total_price, deposit_amount, status) values ('61000000-0000-0000-0000-000000000001', '62000000-0000-0000-0000-000000000002', '2026-12-25 10:00:00+00', '2026-12-26 10:00:00+00', 0, 0, 'confirmed')$$,
  '42501',
  'new row violates row-level security policy for table "bookings"',
  'Runner cannot create bookings'
);

-- Owner cancellation releases the period for another booking.
reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"60000000-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
update public.bookings
set status = 'cancelled'
where id = '63000000-0000-0000-0000-000000000001';
select lives_ok(
  $$insert into public.bookings (customer_id, vehicle_id, pickup_datetime, return_datetime, total_price, deposit_amount, status) values ('61000000-0000-0000-0000-000000000001', '62000000-0000-0000-0000-000000000001', '2026-12-11 10:00:00+00', '2026-12-12 10:00:00+00', 0, 200, 'confirmed')$$,
  'cancelled bookings no longer block the vehicle period'
);

select * from finish();
rollback;
