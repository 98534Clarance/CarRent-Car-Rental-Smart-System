import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';

abstract interface class VehicleRepository {
  Future<List<Vehicle>> listForRole(UserRole role);

  Future<Vehicle> saveOwnerVehicle(Vehicle vehicle);

  Future<void> retireOwnerVehicle(String id);
}

class VehicleRepositoryException implements Exception {
  const VehicleRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SupabaseVehicleRepository implements VehicleRepository {
  SupabaseVehicleRepository(this._client);

  final SupabaseClient _client;

  static const _ownerFields =
      'id, plate_number, brand, model, year, color, daily_rate, default_deposit_amount, current_mileage, status';
  static const _runnerFields =
      'id, plate_number, brand, model, year, color, current_mileage, status';

  @override
  Future<List<Vehicle>> listForRole(UserRole role) async {
    try {
      final rows = role == UserRole.owner
          ? await _client.from('vehicles').select(_ownerFields)
          : await _client.from('runner_vehicles').select(_runnerFields);
      return rows
          .map((row) => Vehicle.fromDatabaseRow(
                row,
                includeRate: role == UserRole.owner,
              ))
          .toList();
    } on PostgrestException catch (error) {
      throw VehicleRepositoryException(_safeMessage(error));
    } catch (_) {
      throw const VehicleRepositoryException(
        'Could not load vehicles. Check your connection and try again.',
      );
    }
  }

  @override
  Future<Vehicle> saveOwnerVehicle(Vehicle vehicle) async {
    final values = <String, Object?>{
      'plate_number': vehicle.plateNumber.trim().toUpperCase(),
      'brand': vehicle.brand.trim(),
      'model': vehicle.model.trim(),
      'year': vehicle.year,
      'color': vehicle.color.trim(),
      'daily_rate': vehicle.dailyRate,
      'default_deposit_amount': vehicle.defaultDepositAmount ?? 0,
      'current_mileage': vehicle.currentMileage,
      'status': vehicle.status,
    };

    try {
      final Map<String, dynamic> row;
      if (vehicle.id == null) {
        row = await _client
            .from('vehicles')
            .insert(values)
            .select(_ownerFields)
            .single();
      } else {
        row = await _client
            .from('vehicles')
            .update(values)
            .eq('id', vehicle.id!)
            .select(_ownerFields)
            .single();
      }
      return Vehicle.fromDatabaseRow(row, includeRate: true);
    } on PostgrestException catch (error) {
      throw VehicleRepositoryException(_safeMessage(error));
    } catch (_) {
      throw const VehicleRepositoryException(
        'Could not save this vehicle. Try again.',
      );
    }
  }

  @override
  Future<void> retireOwnerVehicle(String id) async {
    try {
      await _client.from('vehicles').update({'status': 'retired'}).eq('id', id);
    } on PostgrestException catch (error) {
      throw VehicleRepositoryException(_safeMessage(error));
    } catch (_) {
      throw const VehicleRepositoryException(
        'Could not retire this vehicle. Try again.',
      );
    }
  }

  static String _safeMessage(PostgrestException error) {
    if (error.code == '23505') {
      return 'A vehicle with this plate number already exists.';
    }
    if (error.code == '42501') {
      return 'Your account is not allowed to make this change.';
    }
    return 'Vehicle service is unavailable. Try again in a moment.';
  }
}
