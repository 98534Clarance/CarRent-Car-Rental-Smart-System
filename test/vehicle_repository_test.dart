import 'dart:convert';

import 'package:carrent_smart_system/repositories/vehicle_repository.dart';
import 'package:carrent_smart_system/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _vehicleRow = <String, dynamic>{
  'id': 'vehicle-id',
  'plate_number': 'QAA 4821 C',
  'brand': 'Perodua',
  'model': 'Myvi',
  'year': 2024,
  'color': 'Silver',
  'daily_rate': 135.5,
  'current_mileage': 1200,
  'status': 'available',
};

void main() {
  test('Owner reads use the protected vehicles table and include rate',
      () async {
    final client = _client((_) => [_vehicleRow]);
    addTearDown(client.dispose);
    final repository = SupabaseVehicleRepository(client);

    final vehicles = await repository.listForRole(UserRole.owner);

    expect(vehicles.single.dailyRate, 135.5);
    expect(_lastRequest!.url.path, '/rest/v1/vehicles');
    expect(_lastRequest!.url.queryParameters['select'], contains('daily_rate'));
  });

  test('Runner reads use the safe view and never select a rate', () async {
    final client = _client((_) => [
          Map<String, dynamic>.of(_vehicleRow)..remove('daily_rate'),
        ]);
    addTearDown(client.dispose);
    final repository = SupabaseVehicleRepository(client);

    final vehicles = await repository.listForRole(UserRole.runner);

    expect(vehicles.single.dailyRate, isNull);
    expect(_lastRequest!.url.path, '/rest/v1/runner_vehicles');
    expect(_lastRequest!.url.queryParameters['select'],
        isNot(contains('daily_rate')));
  });

  test('Owner creation sends fields to the protected table and reads the row',
      () async {
    final client = _client((_) => _vehicleRow);
    addTearDown(client.dispose);
    final repository = SupabaseVehicleRepository(client);

    final saved = await repository.saveOwnerVehicle(
      const Vehicle(
        plateNumber: 'qaa 4821 c',
        brand: 'Perodua',
        model: 'Myvi',
        year: 2024,
        color: 'Silver',
        dailyRate: 135.5,
        currentMileage: 1200,
        status: 'available',
      ),
    );

    expect(saved.id, 'vehicle-id');
    expect(_lastRequest!.method, 'POST');
    expect(_lastRequest!.url.path, '/rest/v1/vehicles');
    expect(_lastRequest!.body, contains('"plate_number":"QAA 4821 C"'));
  });

  test('Owner updates and retirement target a vehicle by database id',
      () async {
    final client = _client((request) =>
        request.method == 'PATCH' ? _vehicleRow : const <String, dynamic>{});
    addTearDown(client.dispose);
    final repository = SupabaseVehicleRepository(client);

    await repository.saveOwnerVehicle(
      const Vehicle(
        id: 'vehicle-id',
        plateNumber: 'QAA 4821 C',
        brand: 'Perodua',
        model: 'Myvi',
        year: 2024,
        color: 'Silver',
        dailyRate: 135.5,
        currentMileage: 1200,
        status: 'available',
      ),
    );
    expect(_lastRequest!.method, 'PATCH');
    expect(_lastRequest!.url.queryParameters['id'], 'eq.vehicle-id');

    await repository.retireOwnerVehicle('vehicle-id');
    expect(_lastRequest!.method, 'PATCH');
    expect(_lastRequest!.body, '{"status":"retired"}');
    expect(_lastRequest!.url.queryParameters['id'], 'eq.vehicle-id');
  });
}

http.Request? _lastRequest;

SupabaseClient _client(Object Function(http.Request request) responseFor) {
  final mock = MockClient((request) async {
    final body = responseFor(request);
    _lastRequest = request;
    return http.Response(jsonEncode(body), 200,
        headers: const {'content-type': 'application/json'}, request: request);
  });
  return SupabaseClient(
    'https://vehicle-test.supabase.co',
    'public-test-key',
    httpClient: mock,
  );
}
