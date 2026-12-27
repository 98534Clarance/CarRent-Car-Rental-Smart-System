import 'dart:convert';
import 'dart:typed_data';

import 'package:carrent_smart_system/services/gemini_ocr_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _validExtraction = {
  'full_name': 'TEST CUSTOMER',
  'ic_or_passport': '900101-13-1234',
  'license_number': '900101-13-1234',
  'license_expiry': '2030-01-01',
  'address': 'Test address',
  'confidence_score': 0.92,
};

void main() {
  setUp(GeminiOcrService.clearSessionCache);

  test('does not invoke the Edge Function without consent', () async {
    var requests = 0;
    final service = _service((_) {
      requests++;
      return const _Response(_validExtraction);
    });

    final result = await service.scanCustomerId(
      imageBytes: Uint8List.fromList([1, 2, 3]),
      pdpaConsentConfirmed: false,
    );

    expect(result.success, isFalse);
    expect(result.fallbackToManual, isTrue);
    expect(result.message, contains('consent'));
    expect(requests, 0);
  });

  test('sends a compressed image to the authenticated Edge Function', () async {
    http.Request? request;
    final service = _service((value) {
      request = value;
      return const _Response(_validExtraction);
    });

    final result = await service.scanCustomerId(
      imageBytes: Uint8List.fromList([1, 2, 3]),
      pdpaConsentConfirmed: true,
    );

    expect(result.success, isTrue);
    expect(result.entryMethod, 'ocr');
    expect(result.data?.fullName, 'TEST CUSTOMER');
    expect(request!.url.path, '/functions/v1/ai-document-extract');
    final body = jsonDecode(request!.body) as Map<String, dynamic>;
    expect(body['mime_type'], 'image/jpeg');
    expect(body['consent_confirmed'], isTrue);
    expect(body.containsKey('gemini_api_key'), isFalse);
  });

  test('uses session memory cache for identical image submissions', () async {
    var requests = 0;
    final service = _service((_) {
      requests++;
      return const _Response(_validExtraction);
    });
    final image = Uint8List.fromList([1, 2, 3]);

    await service.scanCustomerId(
      imageBytes: image,
      pdpaConsentConfirmed: true,
    );
    final second = await service.scanCustomerId(
      imageBytes: image,
      pdpaConsentConfirmed: true,
    );

    expect(second.success, isTrue);
    expect(requests, 1);
  });

  test('unreadable and invalid extraction data use manual fallback', () async {
    final service = _service((_) => _Response({
          ..._validExtraction,
          'confidence_score': 0.2,
        }));

    final result = await service.scanCustomerId(
      imageBytes: Uint8List.fromList([1, 2, 3]),
      pdpaConsentConfirmed: true,
    );

    expect(result.success, isFalse);
    expect(result.fallbackToManual, isTrue);
    expect(result.data?.fullName, 'TEST CUSTOMER');
  });

  test('missing licence expiry keeps extracted details for manual entry',
      () async {
    final service = _service((_) => _Response({
          ..._validExtraction,
          'license_expiry': '',
        }));

    final result = await service.scanCustomerId(
      imageBytes: Uint8List.fromList([1, 2, 3]),
      pdpaConsentConfirmed: true,
    );

    expect(result.fallbackToManual, isTrue);
    expect(result.entryMethod, 'manual_fallback');
    expect(result.data?.fullName, 'TEST CUSTOMER');
  });

  test('unreadable document response explains manual fallback', () async {
    final service = _service((_) => const _Response(
          {'error': 'The document could not be read.'},
          statusCode: 422,
        ));

    final result = await service.scanCustomerId(
      imageBytes: Uint8List.fromList([1, 2, 3]),
      pdpaConsentConfirmed: true,
    );

    expect(result.fallbackToManual, isTrue);
    expect(result.message, contains('could not be read'));
    expect(result.message, isNot(contains('unavailable')));
  });

  test('daily scan limit falls back with a safe message', () async {
    final service = _service((_) => const _Response(
          {'message': 'The daily scan limit has been reached.'},
          statusCode: 429,
        ));

    final result = await service.scanCustomerId(
      imageBytes: Uint8List.fromList([1, 2, 3]),
      pdpaConsentConfirmed: true,
    );

    expect(result.success, isFalse);
    expect(result.message, contains('daily scan limit'));
  });
}

class _Response {
  const _Response(this.body, {this.statusCode = 200});

  final Object? body;
  final int statusCode;
}

GeminiOcrService _service(_Response Function(http.Request) handler) {
  final client = SupabaseClient(
    'https://ocr-test.supabase.co',
    'public-test-key',
    httpClient: MockClient((request) async {
      final response = handler(request);
      return http.Response(
        jsonEncode(response.body),
        response.statusCode,
        headers: const {'content-type': 'application/json'},
        request: request,
      );
    }),
  );
  return GeminiOcrService(
    client,
    compress: (bytes) async => bytes,
  );
}
