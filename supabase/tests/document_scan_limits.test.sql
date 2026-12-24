begin;

select plan(6);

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
    '70000000-0000-0000-0000-000000000001',
    'authenticated',
    'authenticated',
    'scan-owner@example.com',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}'
  ),
  (
    '70000000-0000-0000-0000-000000000002',
    'authenticated',
    'authenticated',
    'scan-runner@example.com',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{}'
  );

insert into public.users (id, full_name, email, role, is_active)
values
  (
    '70000000-0000-0000-0000-000000000001',
    'Scan Owner',
    'scan-owner@example.com',
    'owner',
    true
  ),
  (
    '70000000-0000-0000-0000-000000000002',
    'Scan Runner',
    'scan-runner@example.com',
    'runner',
    true
  );

insert into public.customers (
  id,
  full_name,
  ic_or_passport,
  license_number,
  license_expiry,
  phone,
  pdpa_consent,
  created_by
)
values (
  '71000000-0000-0000-0000-000000000001',
  'Scan Test Customer',
  'SCAN-IC-1',
  'SCAN-LIC-1',
  date '2030-01-01',
  '+60123450002',
  true,
  '70000000-0000-0000-0000-000000000001'
);

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub":"70000000-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
select is(
  (select count(*)::integer from public.customers),
  1,
  'Owner can read confirmed customer records'
);
select throws_ok(
  $$select public.consume_document_scan('70000000-0000-0000-0000-000000000001')$$,
  '42501',
  'permission denied for function consume_document_scan',
  'authenticated clients cannot call the scan counter'
);

select set_config(
  'request.jwt.claims',
  '{"sub":"70000000-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
select is(
  (select count(*)::integer from public.customers),
  0,
  'Runner cannot read customer identity records'
);
select throws_ok(
  $$insert into public.customers (full_name, ic_or_passport, license_number, license_expiry, phone, pdpa_consent) values ('Runner Customer', 'RUNNER-IC-1', 'RUNNER-LIC-1', '2030-01-01', '+60123450003', true)$$,
  '42501',
  'new row violates row-level security policy for table "customers"',
  'Runner cannot create customer records'
);

reset role;
select set_config(
  'request.jwt.claims',
  '{"role":"service_role"}',
  true
);
set local role service_role;
select ok(
  public.consume_document_scan('70000000-0000-0000-0000-000000000001'),
  'server-side scan counter allows the first request'
);
do $$
begin
  for request_number in 2..50 loop
    if not public.consume_document_scan(
      '70000000-0000-0000-0000-000000000001'
    ) then
      raise exception 'scan count stopped before request 50';
    end if;
  end loop;
end;
$$;
select ok(
  not public.consume_document_scan('70000000-0000-0000-0000-000000000001'),
  'server-side scan counter blocks request 51'
);

select * from finish();
rollback;
