import 'dart:convert';

import 'package:carrent_smart_system/repositories/booking_repository.dart';
import 'package:carrent_smart_system/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _ownerBookingRow = <String, dynamic>{
  'id': 'booking-id',
  'customer_id': 'customer-id',
  'vehicle_id': 'vehicle-id',
  'assigned_runner_id': 'runner-id',
  'pickup_datetime': '2026-12-10T10:00:00Z',
  'return_datetime': '2026-12-13T10:00:00Z',
  'total_price': 300,
  'deposit_amount': 200,
  'status': 'confirmed',
  'customer': {'full_name': 'Test Customer'},
  'vehicle': {'plate_number': 'ABC 123', 'brand': 'Test', 'model': 'Car'},
  'runner': {'full_name': 'Test Runner'},
};

const _runnerBookingRow = <String, dynamic>{
  'booking_id': 'booking-id',
  'vehicle_id': 'vehicle-id',
  'vehicle_plate_number': 'ABC 123',
  'vehicle_brand': 'Test',
  'vehicle_model': 'Car',
  'customer_name': 'Test Customer',
  'pickup_datetime': '2026-12-10T10:00:00Z',
  'return_datetime': '2026-12-13T10:00:00Z',
  'status': 'confirmed',
};

void main() {
  test('Owner calendar reads bookings and safe customer display fields',
      () async {
    final client = _client((request) {
      if (request.url.path.endsWith('/customers')) {
        return _Response([
          {'id': 'customer-id', 'full_name': 'Test Customer'}
        ]);
      }
      if (request.url.path.endsWith('/users')) {
        return _Response([
          {'id': 'runner-id', 'full_name': 'Test Runner'}
        ]);
      }
      return _Response([_ownerBookingRow]);
    });
    addTearDown(client.dispose);
    final repository = SupabaseBookingRepository(client);

    final bookings = await repository.listForRole(UserRole.owner);
    final customers = await repository.listCustomers();
    final runners = await repository.listActiveRunners();

    expect(bookings.single.totalPrice, 300);
    expect(bookings.single.depositAmount, 200);
    expect(customers.single.fullName, 'Test Customer');
    expect(runners.single.id, 'runner-id');
    expect(_requests[0].url.path, '/rest/v1/bookings');
    expect(_requests[0].url.queryParameters['select'],
        isNot(contains('ic_or_passport')));
    expect(_requests[1].url.queryParameters['select'], 'id,full_name');
    expect(_requests[2].url.queryParameters['role'], 'eq.runner');
  });

  test('Runner calendar queries only the assigned safe schedule view',
      () async {
    final client = _client((_) => _Response([_runnerBookingRow]));
    addTearDown(client.dispose);
    final repository = SupabaseBookingRepository(client);

    final bookings = await repository.listForRole(UserRole.runner);

    expect(bookings.single.totalPrice, isNull);
    expect(bookings.single.depositAmount, isNull);
    expect(_requests.single.url.path, '/rest/v1/runner_booking_schedule');
    expect(_requests.single.url.queryParameters['select'],
        isNot(contains('total_price')));
    expect(_requests.single.url.queryParameters['select'],
        isNot(contains('deposit_amount')));
  });

  test('Owner booking writes persist dates, deposit and Runner assignment',
      () async {
    final client = _client((request) => _Response(_ownerBookingRow));
    addTearDown(client.dispose);
    final repository = SupabaseBookingRepository(client);

    final saved = await repository.saveOwnerBooking(
      BookingDraft(
        customerId: 'customer-id',
        vehicleId: 'vehicle-id',
        pickupDate: DateTime.utc(2026, 12, 10, 10),
        returnDate: DateTime.utc(2026, 12, 13, 10),
        depositAmount: 200,
        runnerId: 'runner-id',
      ),
    );

    expect(saved.id, 'booking-id');
    expect(_requests.single.method, 'POST');
    expect(_requests.single.body, contains('"deposit_amount":200.0'));
    expect(_requests.single.body, contains('"assigned_runner_id":"runner-id"'));
  });

  test('overlap constraint errors are shown as a safe conflict message',
      () async {
    final client = _client((_) => _Response(
          {
            'code': '23P01',
            'message': 'conflicting key value violates exclusion constraint',
            'details': 'internal database detail',
            'hint': null,
          },
          statusCode: 409,
        ));
    addTearDown(client.dispose);
    final repository = SupabaseBookingRepository(client);

    await expectLater(
      repository.saveOwnerBooking(
        BookingDraft(
          customerId: 'customer-id',
          vehicleId: 'vehicle-id',
          pickupDate: DateTime.utc(2026, 12, 10, 10),
          returnDate: DateTime.utc(2026, 12, 13, 10),
          depositAmount: 200,
        ),
      ),
      throwsA(
        isA<BookingRepositoryException>().having(
          (error) => error.message,
          'message',
          contains('overlaps those dates'),
        ),
      ),
    );
  });

  test('rental day math uses a minimum day and rounds partial days up', () {
    final start = DateTime.utc(2026, 12, 10, 10);
    expect(calculateRentalDays(start, start.add(const Duration(hours: 2))), 1);
    expect(calculateRentalDays(start, start.add(const Duration(days: 1))), 1);
    expect(
      calculateRentalDays(
          start, start.add(const Duration(days: 1, seconds: 1))),
      2,
    );
    expect(calculateRentalTotal(100, start, start.add(const Duration(days: 3))),
        300);
  });
}

class _Response {
  const _Response(this.body, {this.statusCode = 200});

  final Object? body;
  final int statusCode;
}

final List<http.Request> _requests = [];

SupabaseClient _client(_Response Function(http.Request request) responseFor) {
  _requests.clear();
  final mock = MockClient((request) async {
    _requests.add(request);
    final response = responseFor(request);
    return http.Response(
      jsonEncode(response.body),
      response.statusCode,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  });
  return SupabaseClient(
    'https://booking-test.supabase.co',
    'public-test-key',
    httpClient: mock,
  );
}
