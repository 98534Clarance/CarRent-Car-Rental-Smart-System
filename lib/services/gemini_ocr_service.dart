import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CustomerOcrData {
  final String fullName;
  final String icOrPassport;
  final String licenseNumber;
  final String licenseExpiry;
  final String address;
  final double confidenceScore;

  CustomerOcrData({
    this.fullName = '',
    this.icOrPassport = '',
    this.licenseNumber = '',
    this.licenseExpiry = '',
    this.address = '',
    this.confidenceScore = 0.0,
  });

  factory CustomerOcrData.fromJson(Map<String, dynamic> json) {
    return CustomerOcrData(
      fullName: (json['full_name'] ?? '').toString(),
      icOrPassport: (json['ic_or_passport'] ?? '').toString(),
      licenseNumber: (json['license_number'] ?? '').toString(),
      licenseExpiry: (json['license_expiry'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      confidenceScore: (json['confidence_score'] is num)
          ? (json['confidence_score'] as num).toDouble()
          : 0.0,
    );
  }
}

class OcrScanResult {
  final bool success;
  final bool fallbackToManual;
  final String entryMethod; // 'ocr' or 'manual_fallback'
  final CustomerOcrData? data;
  final String message;
  final int durationMs;

  OcrScanResult({
    required this.success,
    required this.fallbackToManual,
    required this.entryMethod,
    this.data,
    required this.message,
    required this.durationMs,
  });
}

class _ConsentWithdrawn implements Exception {}

class GeminiOcrService {
  static const Duration ocrTimeout = Duration(seconds: 20); // FR-AI-03
  static const double minConfidence = 0.75;

  /// Compress to JPEG and strip EXIF before sending the image.
  static Future<Uint8List> compressImageForOcr(Uint8List rawBytes) async {
    return await FlutterImageCompress.compressWithList(
      rawBytes,
      minWidth: 1280,
      minHeight: 720,
      quality: 75,
      keepExif: false, // PDPA 2010 data minimization
      format: CompressFormat.jpeg,
    );
  }

  /// FR-AI-02, FR-AI-03, FR-AI-04: Extract NRIC / Licence details with 20s timeout & fallback
  static Future<OcrScanResult> scanCustomerId({
    required Uint8List imageBytes,
    required bool pdpaConsentConfirmed,
    SupabaseClient? client,
    bool Function()? consentStillValid,
  }) async {
    final stopwatch = Stopwatch()..start();

    if (!pdpaConsentConfirmed) {
      stopwatch.stop();
      return OcrScanResult(
        success: false,
        fallbackToManual: true,
        entryMethod: 'manual_fallback',
        message: 'PDPA 2010 consent is required before scanning ID documents.',
        durationMs: stopwatch.elapsedMilliseconds,
      );
    }

    var timedOut = false;
    try {
      final response = await (() async {
        final compressedBytes = await compressImageForOcr(imageBytes);
        if (timedOut || stopwatch.elapsed >= ocrTimeout) {
          throw TimeoutException('OCR timed out');
        }
        if (consentStillValid != null && !consentStillValid()) {
          throw _ConsentWithdrawn();
        }
        final supabase = client ?? Supabase.instance.client;
        return supabase.functions.invoke('customer-ocr', body: {
          'image_base64': base64Encode(compressedBytes),
        });
      })()
          .timeout(ocrTimeout, onTimeout: () {
        timedOut = true;
        throw TimeoutException('OCR timed out');
      });

      stopwatch.stop();

      final parsed = CustomerOcrData.fromJson(
        Map<String, dynamic>.from(response.data as Map),
      );

      final hasCoreFields = parsed.fullName.trim().isNotEmpty &&
          parsed.icOrPassport.trim().isNotEmpty;

      if (!hasCoreFields ||
          !parsed.confidenceScore.isFinite ||
          parsed.confidenceScore < minConfidence ||
          parsed.confidenceScore > 1) {
        return OcrScanResult(
          success: false,
          fallbackToManual: true,
          entryMethod: 'manual_fallback',
          data: parsed,
          message: !hasCoreFields
              ? 'The name or ID number was not detected. Enter the details manually.'
              : 'OCR confidence was too low or invalid. Enter the details manually.',
          durationMs: stopwatch.elapsedMilliseconds,
        );
      }

      return OcrScanResult(
        success: true,
        fallbackToManual: false,
        entryMethod: 'ocr',
        data: parsed,
        message:
            'Read by AI (${(parsed.confidenceScore * 100).round()}% confidence). Check each field.',
        durationMs: stopwatch.elapsedMilliseconds,
      );
    } on _ConsentWithdrawn {
      stopwatch.stop();
      return OcrScanResult(
        success: false,
        fallbackToManual: true,
        entryMethod: 'manual_fallback',
        message: 'Consent was withdrawn before the image was sent.',
        durationMs: stopwatch.elapsedMilliseconds,
      );
    } on TimeoutException {
      stopwatch.stop();
      return OcrScanResult(
        success: false,
        fallbackToManual: true,
        entryMethod: 'manual_fallback',
        message:
            'Timed out after 20s. Switched to manual input (entry_method: manual_fallback).',
        durationMs: stopwatch.elapsedMilliseconds,
      );
    } catch (_) {
      stopwatch.stop();
      return OcrScanResult(
        success: false,
        fallbackToManual: true,
        entryMethod: 'manual_fallback',
        message: 'OCR service unavailable. Switched to manual input.',
        durationMs: stopwatch.elapsedMilliseconds,
      );
    }
  }
}
