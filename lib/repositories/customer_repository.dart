import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';

class CustomerDraft {
  const CustomerDraft({
    required this.fullName,
    required this.icOrPassport,
    required this.licenseNumber,
    required this.licenseExpiry,
    required this.phone,
    required this.address,
    required this.ocrVerified,
    required this.entryMethod,
  });

  final String fullName;
  final String icOrPassport;
  final String licenseNumber;
  final DateTime licenseExpiry;
  final String phone;
  final String address;
  final bool ocrVerified;
  final String entryMethod;
}

abstract interface class CustomerRepository {
  Future<BookingCustomer> saveConfirmed(CustomerDraft draft);
}

class CustomerRepositoryException implements Exception {
  const CustomerRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SupabaseCustomerRepository implements CustomerRepository {
  SupabaseCustomerRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<BookingCustomer> saveConfirmed(CustomerDraft draft) async {
    final name = draft.fullName.trim();
    final identifier = draft.icOrPassport.trim();
    final license = draft.licenseNumber.trim();
    final phone = draft.phone.trim();
    if (name.isEmpty ||
        identifier.isEmpty ||
        license.isEmpty ||
        phone.isEmpty) {
      throw const CustomerRepositoryException(
        'Enter the customer name, ID, licence number, and phone number.',
      );
    }
    if (draft.entryMethod != 'ocr' && draft.entryMethod != 'manual_fallback') {
      throw const CustomerRepositoryException('Invalid customer entry method.');
    }

    try {
      final row = await _client
          .from('customers')
          .insert({
            'full_name': name,
            'ic_or_passport': identifier,
            'license_number': license,
            'license_expiry': _dateOnly(draft.licenseExpiry),
            'phone': phone,
            'address':
                draft.address.trim().isEmpty ? null : draft.address.trim(),
            'ocr_verified': draft.ocrVerified,
            'entry_method': draft.entryMethod,
            'pdpa_consent': true,
            'pdpa_consent_at': DateTime.now().toUtc().toIso8601String(),
          })
          .select('id,full_name')
          .single();
      return BookingCustomer(
        id: row['id'] as String,
        fullName: row['full_name'] as String,
      );
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        throw const CustomerRepositoryException(
          'A customer with this ID or passport already exists.',
        );
      }
      if (error.code == '42501') {
        throw const CustomerRepositoryException(
          'Only an active Owner can save customer details.',
        );
      }
      throw const CustomerRepositoryException(
        'Could not save this customer. Your form is available to retry.',
      );
    } catch (error) {
      if (error is CustomerRepositoryException) rethrow;
      throw const CustomerRepositoryException(
        'Could not save this customer. Your form is available to retry.',
      );
    }
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
