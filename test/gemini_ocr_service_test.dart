import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:carrent_smart_system/services/gemini_ocr_service.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeCompression extends FlutterImageCompressPlatform {
  bool? keepExifValue;
  Future<Uint8List> Function()? result;

  @override
  Future<Uint8List> compressWithList(
    Uint8List image, {
    int minWidth = 1920,
    int minHeight = 1080,
    int quality = 95,
    int rotate = 0,
    int inSampleSize = 1,
    bool autoCorrectionAngle = true,
    CompressFormat format = CompressFormat.jpeg,
    bool keepExif = false,
  }) async {
    keepExifValue = keepExif;
    return result == null ? image : result!();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FlutterImageCompressPlatform previous;
  late _FakeCompression compression;

  setUp(() {
    previous = FlutterImageCompressPlatform.instance;
    compression = _FakeCompression();
    FlutterImageCompressPlatform.instance = compression;
  });
  tearDown(() => FlutterImageCompressPlatform.instance = previous);

  final image = Uint8List.fromList([1, 2, 3]);
  final valid = {
    'full_name': 'TEST CUSTOMER',
    'ic_or_passport': 'TEST-ID',
    'license_number': '',
    'license_expiry': '',
    'address': '',
    'confidence_score': 0.75,
  };

  SupabaseClient clientFor(
          Future<http.Response> Function(http.Request) handler) =>
      SupabaseClient('https://example.test', 'test-anon-key',
          httpClient: MockClient(handler));

  test('rejects missing consent before compression or network', () async {
    final result = await GeminiOcrService.scanCustomerId(
      imageBytes: image,
      pdpaConsentConfirmed: false,
    );
    expect(result.fallbackToManual, isTrue);
    expect(result.message, contains('consent'));
    expect(compression.keepExifValue, isNull);
  });

  test('sends compressed image to Edge Function and parses valid result',
      () async {
    final client = clientFor((request) async {
      expect(request.url.path, '/functions/v1/customer-ocr');
      expect(jsonDecode(request.body), {'image_base64': base64Encode(image)});
      return http.Response(jsonEncode(valid), 200,
          headers: {'content-type': 'application/json'});
    });
    addTearDown(client.dispose);
    final result = await GeminiOcrService.scanCustomerId(
        imageBytes: image, pdpaConsentConfirmed: true, client: client);
    expect(compression.keepExifValue, isFalse);
    expect(result.success, isTrue);
    expect(result.entryMethod, 'ocr');
    expect(result.data!.fullName, 'TEST CUSTOMER');
  });

  for (final change in [
    {'confidence_score': 0.74},
    {'ic_or_passport': ''},
    {'confidence_score': 1.1},
  ]) {
    test('falls back for invalid OCR result $change', () async {
      final client = clientFor((_) async => http.Response(
          jsonEncode({...valid, ...change}), 200,
          headers: {'content-type': 'application/json'}));
      addTearDown(client.dispose);
      final result = await GeminiOcrService.scanCustomerId(
          imageBytes: image, pdpaConsentConfirmed: true, client: client);
      expect(result.success, isFalse);
      expect(result.entryMethod, 'manual_fallback');
      expect(result.fallbackToManual, isTrue);
    });
  }

  test('falls back on Edge Function error', () async {
    final client = clientFor((_) async => http.Response('error', 500));
    addTearDown(client.dispose);
    final result = await GeminiOcrService.scanCustomerId(
        imageBytes: image, pdpaConsentConfirmed: true, client: client);
    expect(result.fallbackToManual, isTrue);
    expect(result.message, contains('unavailable'));
  });

  test('does not upload if consent is withdrawn during compression', () async {
    final pending = Completer<Uint8List>();
    compression.result = () => pending.future;
    var networkCalls = 0;
    final client = clientFor((_) async {
      networkCalls++;
      return http.Response('error', 500);
    });
    addTearDown(client.dispose);
    var consent = true;
    final scan = GeminiOcrService.scanCustomerId(
      imageBytes: image,
      pdpaConsentConfirmed: true,
      client: client,
      consentStillValid: () => consent,
    );
    consent = false;
    pending.complete(image);
    final result = await scan;
    expect(result.fallbackToManual, isTrue);
    expect(result.message, contains('withdrawn'));
    expect(networkCalls, 0);
  });

  testWidgets('times out while compression is stalled', (tester) async {
    final pending = Completer<Uint8List>();
    compression.result = () => pending.future;
    var consentChecks = 0;
    OcrScanResult? result;
    GeminiOcrService.scanCustomerId(
        imageBytes: image,
        pdpaConsentConfirmed: true,
        consentStillValid: () {
          consentChecks++;
          return true;
        }).then((value) => result = value);
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(result?.fallbackToManual, isTrue);
    expect(result?.message, contains('Timed out'));
    pending.complete(image);
    await tester.pump();
    expect(consentChecks, 0);
  });
}
