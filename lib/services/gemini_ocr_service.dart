import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CustomerOcrData {
  const CustomerOcrData({
    this.fullName = '',
    this.icOrPassport = '',
    this.licenseNumber = '',
    this.licenseExpiry = '',
    this.address = '',
    this.confidenceScore = 0,
  });

  final String fullName;
  final String icOrPassport;
  final String licenseNumber;
  final String licenseExpiry;
  final String address;
  final double confidenceScore;

  factory CustomerOcrData.fromJson(Map<String, dynamic> json) {
    String field(String key) => json[key] is String ? json[key] as String : '';
    final confidence = json['confidence_score'];
    return CustomerOcrData(
      fullName: field('full_name'),
      icOrPassport: field('ic_or_passport'),
      licenseNumber: field('license_number'),
      licenseExpiry: field('license_expiry'),
      address: field('address'),
      confidenceScore: confidence is num ? confidence.toDouble() : 0,
    );
  }
}

class OcrScanResult {
  const OcrScanResult({
    required this.success,
    required this.fallbackToManual,
    required this.entryMethod,
    this.data,
    required this.message,
    required this.durationMs,
  });

  final bool success;
  final bool fallbackToManual;
  final String entryMethod;
  final CustomerOcrData? data;
  final String message;
  final int durationMs;
}

abstract interface class CustomerDocumentScanService {
  Future<OcrScanResult> scanCustomerId({
    required Uint8List imageBytes,
    required bool pdpaConsentConfirmed,
  });
}

class GeminiOcrService implements CustomerDocumentScanService {
  GeminiOcrService(
    this._client, {
    Duration timeout = const Duration(seconds: 20),
    Future<Uint8List> Function(Uint8List bytes)? compress,
  })  : _timeout = timeout,
        _compress = compress ?? compressImageForOcr;

  final SupabaseClient _client;
  final Duration _timeout;
  final Future<Uint8List> Function(Uint8List bytes) _compress;
  static const double minConfidence = 0.75;
  static final Map<String, OcrScanResult> _sessionCache = {};

  static Future<Uint8List> compressImageForOcr(Uint8List rawBytes) {
    return FlutterImageCompress.compressWithList(
      rawBytes,
      minWidth: 1280,
      minHeight: 720,
      quality: 75,
      keepExif: false,
      format: CompressFormat.jpeg,
    );
  }

  static void clearSessionCache() => _sessionCache.clear();

  @override
  Future<OcrScanResult> scanCustomerId({
    required Uint8List imageBytes,
    required bool pdpaConsentConfirmed,
  }) async {
    final stopwatch = Stopwatch()..start();
    if (!pdpaConsentConfirmed) {
      return _fallback(
        stopwatch,
        'Customer consent is required before scanning ID documents.',
      );
    }
    if (imageBytes.isEmpty) {
      return _fallback(stopwatch, 'Choose a valid document image to scan.');
    }

    try {
      final compressed = await _compress(imageBytes);
      final cacheKey = sha256.convert(compressed).toString();
      final cached = _sessionCache[cacheKey];
      if (cached != null) return cached;

      final response = await _client.functions.invoke(
        'ai-document-extract',
        body: {
          'image_base64': base64Encode(compressed),
          'mime_type': 'image/jpeg',
          'consent_confirmed': true,
        },
      ).timeout(_timeout);
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const FormatException('Invalid extraction response.');
      }
      final parsed = CustomerOcrData.fromJson(data);
      final hasCoreFields = parsed.fullName.trim().isNotEmpty &&
          parsed.icOrPassport.trim().isNotEmpty;
      if (!hasCoreFields ||
          parsed.confidenceScore < minConfidence ||
          !_validDate(parsed.licenseExpiry)) {
        return _fallback(
          stopwatch,
          'Some details could not be read. Review or enter them manually.',
          data: parsed,
        );
      }

      stopwatch.stop();
      final result = OcrScanResult(
        success: true,
        fallbackToManual: false,
        entryMethod: 'ocr',
        data: parsed,
        message: 'AI-extracted. Please verify every field before saving.',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      _sessionCache[cacheKey] = result;
      return result;
    } on TimeoutException {
      return _fallback(
        stopwatch,
        'The scan timed out after 20 seconds. Enter details manually or retry.',
      );
    } on FunctionException catch (error) {
      return _fallback(stopwatch, _safeFunctionMessage(error));
    } catch (_) {
      return _fallback(
        stopwatch,
        'The scan could not be completed. Enter details manually or retry.',
      );
    }
  }

  static OcrScanResult _fallback(
    Stopwatch stopwatch,
    String message, {
    CustomerOcrData? data,
  }) {
    stopwatch.stop();
    return OcrScanResult(
      success: false,
      fallbackToManual: true,
      entryMethod: 'manual_fallback',
      data: data,
      message: message,
      durationMs: stopwatch.elapsedMilliseconds,
    );
  }

  static bool _validDate(String value) {
    final parsed = DateTime.tryParse(value);
    return parsed != null &&
        value ==
            '${parsed.year.toString().padLeft(4, '0')}-'
                '${parsed.month.toString().padLeft(2, '0')}-'
                '${parsed.day.toString().padLeft(2, '0')}';
  }

  static String _safeFunctionMessage(FunctionException error) {
    final status = error.status;
    if (status == 401 || status == 403) {
      return 'Only an active Owner can use document scanning.';
    }
    if (status == 429) {
      return 'The daily scan limit has been reached. Continue with manual entry.';
    }
    if (status == 422) {
      return 'The document could not be read. Enter details manually or retry.';
    }
    return 'The scan service is unavailable. Enter details manually or retry.';
  }
}
