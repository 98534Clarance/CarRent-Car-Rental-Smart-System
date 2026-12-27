import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:carrent_smart_system/repositories/customer_repository.dart';
import 'package:carrent_smart_system/screens/scan_customer_screen.dart';
import 'package:carrent_smart_system/services/gemini_ocr_service.dart';
import 'package:carrent_smart_system/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

class _Scanner implements CustomerDocumentScanService {
  int calls = 0;
  Future<OcrScanResult> Function()? result;

  @override
  Future<OcrScanResult> scanCustomerId({
    required Uint8List imageBytes,
    required bool pdpaConsentConfirmed,
  }) {
    calls++;
    expect(pdpaConsentConfirmed, isTrue);
    return result!();
  }
}

class _CustomerRepository implements CustomerRepository {
  int saves = 0;

  @override
  Future<BookingCustomer> saveConfirmed(CustomerDraft draft) async {
    saves++;
    return BookingCustomer(id: 'test-customer', fullName: draft.fullName);
  }
}

void main() {
  late _Scanner scanner;
  late _CustomerRepository customers;
  late int pickerCalls;
  late ImageSource? source;
  late Uint8List? image;
  late bool pickerFails;

  setUp(() {
    scanner = _Scanner();
    customers = _CustomerRepository();
    pickerCalls = 0;
    source = null;
    image = null;
    pickerFails = false;
  });

  Widget app({CustomerImagePicker? pickImage}) => MultiProvider(
        providers: [
          Provider<CustomerDocumentScanService>.value(value: scanner),
          Provider<CustomerRepository>.value(value: customers),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ScanCustomerScreen(
              pickImage: pickImage ??
                  (selectedSource) async {
                    pickerCalls++;
                    source = selectedSource;
                    if (pickerFails) throw StateError('Picker unavailable');
                    return image;
                  },
            ),
          ),
        ),
      );

  Future<void> consent(WidgetTester tester) async {
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pump();
  }

  testWidgets('starts blank and blocks both pickers without consent',
      (tester) async {
    await tester.pumpWidget(app());
    expect(
        tester
            .widget<CheckboxListTile>(find.byType(CheckboxListTile).first)
            .value,
        false);
    for (final field
        in tester.widgetList<TextFormField>(find.byType(TextFormField))) {
      expect(field.controller!.text, isEmpty);
    }
    await tester.tap(find.text('Scan with camera'));
    await tester.pump();
    await tester.tap(find.text('Choose image'));
    await tester.pump();
    expect(pickerCalls, 0);
    expect(scanner.calls, 0);
    expect(find.textContaining('Confirm customer consent'), findsOneWidget);
  });

  testWidgets('handles cancelled selection and picker errors', (tester) async {
    await tester.pumpWidget(app());
    await consent(tester);
    await tester.tap(find.text('Scan with camera'));
    await tester.pump();
    expect(source, ImageSource.camera);
    expect(scanner.calls, 0);

    pickerFails = true;
    await tester.tap(find.text('Choose image'));
    await tester.pump();
    expect(source, ImageSource.gallery);
    expect(find.textContaining('could not be completed'), findsOneWidget);
  });

  testWidgets('shows scan progress, prevents duplicates and allows review',
      (tester) async {
    image = Uint8List.fromList([1, 2, 3]);
    final pending = Completer<OcrScanResult>();
    scanner.result = () => pending.future;
    await tester.pumpWidget(app());
    await consent(tester);
    await tester.tap(find.text('Choose image'));
    await tester.pump();
    expect(scanner.calls, 1);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Choose image'),
          )
          .onPressed,
      isNull,
    );
    pending.complete(const OcrScanResult(
      success: true,
      fallbackToManual: false,
      entryMethod: 'ocr',
      data: CustomerOcrData(
        fullName: 'TEST CUSTOMER',
        icOrPassport: 'TEST-ID',
        confidenceScore: 0.9,
      ),
      message: 'Review the result.',
      durationMs: 1,
    ));
    await tester.pump();
    final name = find.byType(TextFormField).first;
    expect(
        tester.widget<TextFormField>(name).controller!.text, 'TEST CUSTOMER');
    await tester.enterText(name, 'CORRECTED');
    expect(tester.widget<TextFormField>(name).controller!.text, 'CORRECTED');
  });

  testWidgets('OCR failure keeps manual entry and explains the failure',
      (tester) async {
    image = Uint8List.fromList([1, 2, 3]);
    scanner.result = () async => const OcrScanResult(
          success: false,
          fallbackToManual: true,
          entryMethod: 'manual_fallback',
          message: 'Low confidence. Enter details manually.',
          durationMs: 1,
        );
    await tester.pumpWidget(app());
    await consent(tester);
    await tester.tap(find.text('Scan with camera'));
    await tester.pump();
    expect(find.textContaining('Low confidence'), findsOneWidget);
    expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text,
        isEmpty);
  });

  testWidgets('consent cannot be changed while a scan is in flight',
      (tester) async {
    image = Uint8List.fromList([1, 2, 3]);
    final pending = Completer<OcrScanResult>();
    scanner.result = () => pending.future;
    await tester.pumpWidget(app());
    await consent(tester);
    await tester.tap(find.text('Scan with camera'));
    await tester.pump();
    expect(
      tester
          .widget<CheckboxListTile>(find.byType(CheckboxListTile).first)
          .onChanged,
      isNull,
    );
    pending.complete(const OcrScanResult(
      success: false,
      fallbackToManual: true,
      entryMethod: 'manual_fallback',
      message: 'Enter details manually.',
      durationMs: 1,
    ));
    await tester.pump();
  });

  testWidgets('previews, replaces and clears a selected document',
      (tester) async {
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aWQAAAAASUVORK5CYII=');
    image = png;
    scanner.result = () async => const OcrScanResult(
          success: false,
          fallbackToManual: true,
          entryMethod: 'manual_fallback',
          message: 'Enter details manually.',
          durationMs: 1,
        );
    await tester.pumpWidget(app());
    await consent(tester);
    await tester.tap(find.text('Scan with camera'));
    await tester.pumpAndSettle();
    expect(find.text('Selected document'), findsOneWidget);
    expect(find.text('Image preview unavailable.'), findsNothing);
    expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        same(png));

    image = Uint8List.fromList(png);
    await tester.tap(find.text('Choose image'));
    await tester.pumpAndSettle();
    expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        same(image));
    image = null;
    await tester.tap(find.text('Choose image'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);

    await consent(tester);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Selected document'), findsNothing);
  });

  testWidgets('discard selection when consent is withdrawn during picker',
      (tester) async {
    final pending = Completer<Uint8List?>();
    await tester.pumpWidget(app(pickImage: (_) => pending.future));
    await consent(tester);
    await tester.tap(find.text('Choose image'));
    await tester.pump();
    await consent(tester);
    await consent(tester);
    pending.complete(Uint8List.fromList([1, 2, 3]));
    await tester.pump();
    expect(scanner.calls, 0);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('clears document preview after a successful customer save',
      (tester) async {
    image = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aWQAAAAASUVORK5CYII=');
    scanner.result = () async => const OcrScanResult(
          success: true,
          fallbackToManual: false,
          entryMethod: 'ocr',
          data: CustomerOcrData(
            fullName: 'TEST CUSTOMER',
            icOrPassport: 'TEST-ID',
            licenseNumber: 'TEST-LICENCE',
            licenseExpiry: '2030-01-01',
            confidenceScore: 0.9,
          ),
          message: 'Review the result.',
          durationMs: 1,
        );
    await tester.pumpWidget(app());
    await consent(tester);
    await tester.tap(find.text('Scan with camera'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);

    final phone = find.byType(TextFormField).at(4);
    await tester.ensureVisible(phone);
    await tester.enterText(phone, '0123456789');
    final reviewed = find.byType(CheckboxListTile).at(1);
    await tester.ensureVisible(reviewed);
    await tester.tap(reviewed);
    await tester.pump();
    final save = find.text('Review and save customer');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(customers.saves, 1);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Selected document'), findsNothing);
  });
}
