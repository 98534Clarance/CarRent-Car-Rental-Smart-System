import 'package:carrent_smart_system/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const row = <String, dynamic>{
    'id': 'vehicle-id',
    'plate_number': 'QAA 4821 C',
    'brand': 'Perodua',
    'model': 'Myvi',
    'year': 2024,
    'color': null,
    'daily_rate': 135.50,
    'current_mileage': 1200,
    'status': 'available',
  };

  test('maps an Owner row including its rate', () {
    final vehicle = Vehicle.fromDatabaseRow(row, includeRate: true);

    expect(vehicle.id, 'vehicle-id');
    expect(vehicle.dailyRate, 135.5);
    expect(vehicle.color, isEmpty);
  });

  test('drops rates from Runner-safe rows', () {
    final vehicle = Vehicle.fromDatabaseRow(row, includeRate: false);

    expect(vehicle.dailyRate, isNull);
    expect(vehicle.plateNumber, 'QAA 4821 C');
  });
}
