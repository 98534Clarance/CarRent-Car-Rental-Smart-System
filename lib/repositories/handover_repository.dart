import 'package:supabase_flutter/supabase_flutter.dart';

class HandoverDraft {
  const HandoverDraft({
    required this.bookingId,
    required this.runnerId,
    required this.type,
    required this.odometerKm,
    required this.fuelPercent,
    required this.fuelUsedLiters,
    required this.notes,
    required this.damageReported,
    required this.runnerSignature,
    required this.customerSignature,
  });
  final String bookingId, runnerId, type, notes, runnerSignature, customerSignature;
  final int odometerKm, fuelPercent;
  final double fuelUsedLiters;
  final bool damageReported;
}

abstract interface class HandoverRepository {
  Future<List<Map<String, dynamic>>> assignedBookings();
  Future<void> save(HandoverDraft draft);
  Future<List<Map<String, dynamic>>> fuelEfficiency();
}

class SupabaseHandoverRepository implements HandoverRepository {
  SupabaseHandoverRepository(this.client);
  final SupabaseClient client;

  @override
  Future<List<Map<String, dynamic>>> assignedBookings() async {
    final rows = await client.from('runner_booking_schedule').select('booking_id,vehicle_plate_number,customer_name');
    return rows.cast<Map<String, dynamic>>();
  }

  @override
  Future<void> save(HandoverDraft d) async {
    try {
      await client.from('handovers').insert({
        'booking_id': d.bookingId, 'runner_id': d.runnerId, 'type': d.type,
        'odometer_reading': d.odometerKm, 'fuel_level_percent': d.fuelPercent,
        'fuel_used_liters': d.fuelUsedLiters, 'exterior_condition_notes': d.notes,
        'damage_reported': d.damageReported, 'customer_acknowledged': true,
        'runner_signature': d.runnerSignature.trim(),
        'customer_signature': d.customerSignature.trim(),
        'signed_at': DateTime.now().toUtc().toIso8601String(),
      });
    } on PostgrestException {
      throw Exception('Could not save the signed handover. Check assignment and try again.');
    } catch (_) {
      throw Exception('Could not save the signed handover. Try again.');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fuelEfficiency() async {
    try {
      final rows = await client.from('owner_vehicle_fuel_efficiency').select();
      return rows.cast<Map<String, dynamic>>();
    } catch (_) {
      throw Exception('Could not load fuel efficiency data.');
    }
  }
}
