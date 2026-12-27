import 'dart:async';
import 'dart:convert';

import 'package:carrent_smart_system/screens/scan_customer_screen.dart';
import 'package:carrent_smart_system/services/gemini_ocr_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Picker extends ImagePicker {
  int calls = 0;
  ImageSource? source;
  XFile? image;
  Object? error;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    calls++;
    this.source = source;
    if (error != null) throw error!;
    return image;
  }
}

void main() {
  final imageBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aWQAAAAASUVORK5CYII=');
  late SupabaseClient client;
  late _Picker picker;
  setUp(() {
    client = SupabaseClient('https://example.test', 'test-anon-key');
    picker = _Picker();
  });
  tearDown(() => client.dispose());

  Widget app({CustomerIdScanner? scanner}) => Provider<SupabaseClient>.value(
        value: client,
        child: MaterialApp(
          home: Scaffold(
              body: ScanCustomerScreen(picker: picker, scanner: scanner)),
        ),
      );

  testWidgets('starts blank and blocks both pickers without consent',
      (tester) async {
    await tester.pumpWidget(app());
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        false);
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller!.text, isEmpty);
    }
    await tester.tap(find.text('Take photo'));
    await tester.pump();
    await tester.tap(find.text('Choose from gallery'));
    await tester.pump();
    expect(picker.calls, 0);
    expect(find.textContaining('consent box'), findsOneWidget);
    expect(find.text('Saving customer details is not yet connected.'),
        findsOneWidget);
  });

  testWidgets('handles cancellation and denied permissions', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Take photo'));
    await tester.pump();
    expect(picker.source, ImageSource.camera);
    expect(find.text('No image selected.'), findsOneWidget);
    picker.error = PlatformException(code: 'camera_access_denied');
    await tester.tap(find.text('Choose from gallery'));
    await tester.pump();
    expect(picker.source, ImageSource.gallery);
    expect(find.textContaining('Permission denied'), findsOneWidget);
  });

  testWidgets('previews image, prevents duplicate scans and allows review',
      (tester) async {
    picker.image = XFile.fromData(imageBytes, name: 'id.png');
    final pending = Completer<OcrScanResult>();
    var scans = 0;
    final expectedClient = client;
    await tester.pumpWidget(app(scanner: ({
      required imageBytes,
      required pdpaConsentConfirmed,
      required client,
      required consentStillValid,
    }) {
      expect(pdpaConsentConfirmed, isTrue);
      expect(client, same(expectedClient));
      scans++;
      return pending.future;
    }));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Choose from gallery'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.text('Scan ID'));
    await tester.pump();
    expect(scans, 1);
    expect(
        tester
            .widget<ElevatedButton>(
                find.widgetWithText(ElevatedButton, 'Scan ID'))
            .onPressed,
        isNull);
    pending.complete(OcrScanResult(
      success: true,
      fallbackToManual: false,
      entryMethod: 'ocr',
      data: CustomerOcrData(
          fullName: 'TEST CUSTOMER',
          icOrPassport: 'TEST-ID',
          confidenceScore: 0.9),
      message: 'Review the result.',
      durationMs: 1,
    ));
    await tester.pump();
    expect(find.text('OCR result - review and correct each field'),
        findsOneWidget);
    final name = find.byType(TextField).first;
    expect(tester.widget<TextField>(name).controller!.text, 'TEST CUSTOMER');
    await tester.enterText(name, 'CORRECTED');
    expect(tester.widget<TextField>(name).controller!.text, 'CORRECTED');
  });

  testWidgets('OCR failure keeps manual entry and explains the failure',
      (tester) async {
    picker.image = XFile.fromData(imageBytes, name: 'id.png');
    await tester.pumpWidget(app(
        scanner: ({
      required imageBytes,
      required pdpaConsentConfirmed,
      required client,
      required consentStillValid,
    }) async =>
            OcrScanResult(
              success: false,
              fallbackToManual: true,
              entryMethod: 'manual_fallback',
              message: 'Low confidence. Enter details manually.',
              durationMs: 1,
            )));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan ID'));
    await tester.pump();
    expect(find.text('Manual entry'), findsOneWidget);
    expect(find.textContaining('Low confidence'), findsOneWidget);
  });

  testWidgets('withdrawn consent discards an in-flight OCR result',
      (tester) async {
    picker.image = XFile.fromData(imageBytes, name: 'id.png');
    final pending = Completer<OcrScanResult>();
    await tester.pumpWidget(app(
        scanner: ({
      required imageBytes,
      required pdpaConsentConfirmed,
      required client,
      required consentStillValid,
    }) =>
            pending.future));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan ID'));
    await tester.pump();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    pending.complete(OcrScanResult(
      success: true,
      fallbackToManual: false,
      entryMethod: 'ocr',
      data: CustomerOcrData(fullName: 'TEST CUSTOMER', icOrPassport: 'TEST-ID'),
      message: 'Review the result.',
      durationMs: 1,
    ));
    await tester.pump();
    expect(find.text('Manual entry'), findsOneWidget);
    expect(find.textContaining('Consent withdrawn'), findsOneWidget);
    expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty);
    expect(find.text('Scan ID'), findsNothing);
  });
}
