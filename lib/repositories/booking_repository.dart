import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';

abstract interface class BookingRepository {
  Future<List<BookingItem>> listForRole(UserRole role);

  Future<List<BookingCustomer>> listCustomers();

  Future<List<BookingRunner>> listActiveRunners();

  Future<BookingItem> saveOwnerBooking(
    BookingDraft draft, {
    String? bookingId,
  });

  Future<void> cancelOwnerBooking(String bookingId);
}

class BookingRepositoryException implements Exception {
  const BookingRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SupabaseBookingRepository implements BookingRepository {
  SupabaseBookingRepository(this._client);

  final SupabaseClient _client;

  static const _ownerFields =
      'id,customer_id,vehicle_id,assigned_runner_id,pickup_datetime,return_datetime,total_price,deposit_amount,status,customer:customers!bookings_customer_id_fkey(full_name),vehicle:vehicles!bookings_vehicle_id_fkey(plate_number,brand,model),runner:users!bookings_assigned_runner_id_fkey(full_name)';
  static const _runnerFields =
      'booking_id,vehicle_id,vehicle_plate_number,vehicle_brand,vehicle_model,customer_name,pickup_datetime,return_datetime,status';

  @override
  Future<List<BookingItem>> listForRole(UserRole role) async {
    try {
      final rows = role == UserRole.owner
          ? await _client
              .from('bookings')
              .select(_ownerFields)
              .neq('status', 'cancelled')
              .order('pickup_datetime')
          : await _client
              .from('runner_booking_schedule')
              .select(_runnerFields)
              .order('pickup_datetime');
      return rows
          .map((row) =>
              role == UserRole.owner ? _ownerBooking(row) : _runnerBooking(row))
          .toList();
    } on PostgrestException catch (error) {
      throw BookingRepositoryException(_safeMessage(error));
    } catch (_) {
      throw const BookingRepositoryException(
        'Could not load the booking schedule. Try again.',
      );
    }
  }

  @override
  Future<List<BookingCustomer>> listCustomers() async {
    try {
      final rows = await _client
          .from('customers')
          .select('id,full_name')
          .order('full_name');
      return rows
          .map((row) => BookingCustomer(
                id: row['id'] as String,
                fullName: row['full_name'] as String,
              ))
          .toList();
    } on PostgrestException catch (error) {
      throw BookingRepositoryException(_safeMessage(error));
    } catch (_) {
      throw const BookingRepositoryException(
        'Could not load customers. Try again.',
      );
    }
  }

  @override
  Future<List<BookingRunner>> listActiveRunners() async {
    try {
      final rows = await _client
          .from('users')
          .select('id,full_name')
          .eq('role', 'runner')
          .eq('is_active', true)
          .order('full_name');
      return rows
          .map((row) => BookingRunner(
                id: row['id'] as String,
                fullName: row['full_name'] as String,
              ))
          .toList();
    } on PostgrestException catch (error) {
      throw BookingRepositoryException(_safeMessage(error));
    } catch (_) {
      throw const BookingRepositoryException(
        'Could not load active Runners. Try again.',
      );
    }
  }

  @override
  Future<BookingItem> saveOwnerBooking(
    BookingDraft draft, {
    String? bookingId,
  }) async {
    if (!draft.returnDate.isAfter(draft.pickupDate)) {
      throw const BookingRepositoryException(
        'Return time must be after pick-up time.',
      );
    }
    if (draft.depositAmount < 0) {
      throw const BookingRepositoryException(
        'Deposit cannot be negative.',
      );
    }
    final payload = <String, Object?>{
      'customer_id': draft.customerId,
      'vehicle_id': draft.vehicleId,
      'pickup_datetime': draft.pickupDate.toUtc().toIso8601String(),
      'return_datetime': draft.returnDate.toUtc().toIso8601String(),
      'deposit_amount': draft.depositAmount,
      'assigned_runner_id': draft.runnerId,
    };

    try {
      final Map<String, dynamic> row;
      if (bookingId == null) {
        row = await _client
            .from('bookings')
            .insert(payload)
            .select(_ownerFields)
            .single();
      } else {
        row = await _client
            .from('bookings')
            .update(payload)
            .eq('id', bookingId)
            .select(_ownerFields)
            .single();
      }
      return _ownerBooking(row);
    } on PostgrestException catch (error) {
      throw BookingRepositoryException(_safeMessage(error));
    } catch (_) {
      throw const BookingRepositoryException(
        'Could not save the booking. Your form is still available to retry.',
      );
    }
  }

  @override
  Future<void> cancelOwnerBooking(String bookingId) async {
    try {
      await _client
          .from('bookings')
          .update({'status': 'cancelled'}).eq('id', bookingId);
    } on PostgrestException catch (error) {
      throw BookingRepositoryException(_safeMessage(error));
    } catch (_) {
      throw const BookingRepositoryException(
        'Could not cancel the booking. Try again.',
      );
    }
  }

  static BookingItem _ownerBooking(Map<String, dynamic> row) {
    final customer = row['customer'] as Map<String, dynamic>?;
    final vehicle = row['vehicle'] as Map<String, dynamic>?;
    final runner = row['runner'] as Map<String, dynamic>?;
    return BookingItem(
      id: row['id'] as String,
      customerId: row['customer_id'] as String,
      vehicleId: row['vehicle_id'] as String,
      assignedRunnerId: row['assigned_runner_id'] as String?,
      customerName: customer?['full_name'] as String? ?? 'Customer',
      vehiclePlate: vehicle?['plate_number'] as String? ?? '',
      vehicleName:
          '${vehicle?['brand'] ?? ''} ${vehicle?['model'] ?? ''}'.trim(),
      pickupDate: DateTime.parse(row['pickup_datetime'] as String),
      returnDate: DateTime.parse(row['return_datetime'] as String),
      totalPrice: (row['total_price'] as num).toDouble(),
      depositAmount: (row['deposit_amount'] as num).toDouble(),
      status: row['status'] as String,
      assignedRunner: runner?['full_name'] as String? ?? 'Unassigned',
    );
  }

  static BookingItem _runnerBooking(Map<String, dynamic> row) {
    return BookingItem(
      id: row['booking_id'] as String,
      vehicleId: row['vehicle_id'] as String,
      customerName: row['customer_name'] as String,
      vehiclePlate: row['vehicle_plate_number'] as String,
      vehicleName:
          '${row['vehicle_brand'] as String} ${row['vehicle_model'] as String}',
      pickupDate: DateTime.parse(row['pickup_datetime'] as String),
      returnDate: DateTime.parse(row['return_datetime'] as String),
      totalPrice: null,
      depositAmount: null,
      status: row['status'] as String,
      assignedRunner: '',
    );
  }

  static String _safeMessage(PostgrestException error) {
    if (error.code == '23P01') {
      return 'This vehicle already has a booking that overlaps those dates.';
    }
    if (error.code == '23514') {
      return 'That vehicle is not available for booking.';
    }
    if (error.code == '42501') {
      return 'Your account is not allowed to change bookings.';
    }
    if (error.code == '23503') {
      return 'Select a current customer and vehicle before saving.';
    }
    return 'Booking service is unavailable. Try again in a moment.';
  }
}
