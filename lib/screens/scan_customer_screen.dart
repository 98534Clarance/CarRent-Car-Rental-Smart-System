import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/gemini_ocr_service.dart';

typedef CustomerIdScanner = Future<OcrScanResult> Function({
  required Uint8List imageBytes,
  required bool pdpaConsentConfirmed,
  required SupabaseClient client,
  required bool Function() consentStillValid,
});

class ScanCustomerScreen extends StatefulWidget {
  const ScanCustomerScreen({super.key, this.picker, this.scanner});

  final ImagePicker? picker;
  final CustomerIdScanner? scanner;

  @override
  State<ScanCustomerScreen> createState() => _ScanCustomerScreenState();
}

class _ScanCustomerScreenState extends State<ScanCustomerScreen> {
  static const _primary = Color(0xFF0E4D64);
  static const _maxImageBytes = 12 * 1024 * 1024;
  late final ImagePicker _picker = widget.picker ?? ImagePicker();
  final _nameCtrl = TextEditingController();
  final _icCtrl = TextEditingController();
  final _licNoCtrl = TextEditingController();
  final _licExpCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();

  bool _pdpaConsent = false;
  bool _busy = false;
  Uint8List? _imageBytes;
  String _entryMethod = 'manual_fallback';
  String? _message;
  int _consentVersion = 0;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _icCtrl.dispose();
    _licNoCtrl.dispose();
    _licExpCtrl.dispose();
    _phoneCtrl.dispose();
    _addrCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_busy) return;
    if (!_pdpaConsent) {
      setState(() =>
          _message = 'Check the consent box before choosing an ID image.');
      return;
    }
    final consentVersion = _consentVersion;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final image =
          await _picker.pickImage(source: source, requestFullMetadata: false);
      if (!mounted || consentVersion != _consentVersion) return;
      if (image == null) {
        setState(() => _message = 'No image selected.');
        return;
      }
      if (await image.length() > _maxImageBytes) {
        if (mounted) {
          setState(() =>
              _message = 'Image is too large. Choose an image under 12 MB.');
        }
        return;
      }
      final bytes = await image.readAsBytes();
      if (!mounted || consentVersion != _consentVersion) return;
      if (bytes.length > _maxImageBytes) {
        setState(() =>
            _message = 'Image is too large. Choose an image under 12 MB.');
        return;
      }
      if (bytes.isEmpty) {
        setState(() =>
            _message = 'The selected image is empty. Choose another image.');
        return;
      }
      setState(() {
        _imageBytes = bytes;
        _entryMethod = 'manual_fallback';
        _nameCtrl.clear();
        _icCtrl.clear();
        _licNoCtrl.clear();
        _licExpCtrl.clear();
        _addrCtrl.clear();
        _message = 'Image selected. Select Scan ID to extract details.';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      final code = error.code.toLowerCase();
      setState(() {
        _message = code.contains('denied') || code.contains('permission')
            ? 'Permission denied. Allow camera or photo access in device settings and try again.'
            : 'Could not open the camera or gallery. Check that it is available and try again.';
      });
    } catch (_) {
      if (mounted) {
        setState(() => _message =
            'Could not read the image or open the picker. Try another image.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    if (_busy || _imageBytes == null) return;
    if (!_pdpaConsent) {
      setState(() => _message = 'Check the consent box before scanning.');
      return;
    }
    final consentVersion = _consentVersion;
    final client = context.read<SupabaseClient>();
    setState(() {
      _busy = true;
      _entryMethod = 'manual_fallback';
      _message = null;
    });
    try {
      final scanner = widget.scanner ?? GeminiOcrService.scanCustomerId;
      final result = await scanner(
        imageBytes: _imageBytes!,
        pdpaConsentConfirmed: true,
        client: client,
        consentStillValid: () =>
            mounted && _pdpaConsent && consentVersion == _consentVersion,
      );
      if (!mounted || consentVersion != _consentVersion) return;
      setState(() {
        _message = result.message;
        if (result.success && result.data != null) {
          final data = result.data!;
          _entryMethod = 'ocr';
          _nameCtrl.text = data.fullName;
          _icCtrl.text = data.icOrPassport;
          _licNoCtrl.text = data.licenseNumber;
          _licExpCtrl.text = data.licenseExpiry;
          _addrCtrl.text = data.address;
        }
      });
    } catch (_) {
      if (mounted && consentVersion == _consentVersion) {
        setState(() => _message = 'OCR failed. Enter the details manually.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Customer ID scan',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _pdpaConsent,
            activeColor: _primary,
            title:
                const Text('Customer agreed to the PDPA personal data notice'),
            onChanged: (value) => setState(() {
              _pdpaConsent = value ?? false;
              if (!_pdpaConsent) {
                _consentVersion++;
                _imageBytes = null;
                _entryMethod = 'manual_fallback';
                _message = 'Consent withdrawn. An already-sent request may '
                    'still be processing; its result will be discarded.';
              }
            }),
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _pickImage(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Take photo'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _pickImage(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose from gallery'),
              ),
            ],
          ),
          if (_imageBytes != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                _imageBytes!,
                height: 180,
                width: double.infinity,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) =>
                    const Text('Cannot preview this image.'),
              ),
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: _busy ? null : _scan,
              child: const Text('Scan ID'),
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
            const Text('Processing, please wait...'),
          ],
          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(_message!, key: const Key('scanMessage')),
          ],
          const SizedBox(height: 16),
          Text(_entryMethod == 'ocr'
              ? 'OCR result - review and correct each field'
              : 'Manual entry'),
          const SizedBox(height: 8),
          _field('Full name', _nameCtrl),
          _field('IC / Passport number', _icCtrl),
          _field('Licence number', _licNoCtrl),
          _field('Licence expiry (YYYY-MM-DD)', _licExpCtrl),
          _field('Phone', _phoneCtrl),
          _field('Address', _addrCtrl),
          const SizedBox(height: 12),
          const Text('Saving customer details is not yet connected.'),
          const SizedBox(height: 8),
          const ElevatedButton(
              onPressed: null, child: Text('Save unavailable')),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF44545F),
              ),
            ),
          ),
          TextField(
            controller: controller,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}
