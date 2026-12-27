import 'dart:convert';

import 'package:carrent_smart_system/repositories/customer_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('confirmed customer write includes consent and selected data only',
      () async {
    http.Request? captured;
    final client = _client((request) {
      captured = request;
      return _Response({
        'id': 'customer-id',
        'full_name': 'Test Customer',
      });
    });
    addTearDown(client.dispose);
    final repository = SupabaseCustomerRepository(client);

    final customer = await repository.saveConfirmed(_draft());

    expect(customer.id, 'customer-id');
    expect(captured!.method, 'POST');
    final body = jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(body['pdpa_consent'], isTrue);
    expect(body['ocr_verified'], isTrue);
    expect(body['entry_method'], 'ocr');
    expect(body.containsKey('image'), isFalse);
    expect(body.containsKey('created_by'), isFalse);
  });

  test('duplicate customer identifiers return a safe message', () async {
    final client = _client((_) => _Response(
          {'code': '23505', 'message': 'duplicate key'},
          statusCode: 409,
        ));
    addTearDown(client.dispose);
    final repository = SupabaseCustomerRepository(client);

    await expectLater(
      repository.saveConfirmed(_draft()),
      throwsA(
        isA<CustomerRepositoryException>().having(
          (error) => error.message,
          'message',
          contains('already exists'),
        ),
      ),
    );
  });

  test('invalid required fields fail before a request is sent', () async {
    var requestSent = false;
    final client = _client((_) {
      requestSent = true;
      return _Response({});
    });
    addTearDown(client.dispose);
    final repository = SupabaseCustomerRepository(client);

    await expectLater(
      repository.saveConfirmed(_draft(fullName: '')),
      throwsA(isA<CustomerRepositoryException>()),
    );
    expect(requestSent, isFalse);
  });
}

CustomerDraft _draft({String fullName = 'Test Customer'}) => CustomerDraft(
      fullName: fullName,
      icOrPassport: '900101-13-1234',
      licenseNumber: '900101-13-1234',
      licenseExpiry: DateTime(2030, 1, 1),
      phone: '+60123450000',
      address: 'Test address',
      ocrVerified: true,
      entryMethod: 'ocr',
    );

class _Response {
  const _Response(this.body, {this.statusCode = 200});

  final Object? body;
  final int statusCode;
}

SupabaseClient _client(_Response Function(http.Request request) handler) {
  final httpClient = MockClient((request) async {
    final response = handler(request);
    return http.Response(
      jsonEncode(response.body),
      response.statusCode,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  });
  return SupabaseClient(
    'https://customer-test.supabase.co',
    'public-test-key',
    httpClient: httpClient,
  );
}
