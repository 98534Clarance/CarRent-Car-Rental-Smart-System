import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../repositories/customer_repository.dart';
import '../services/gemini_ocr_service.dart';

typedef CustomerImagePicker = Future<Uint8List?> Function(ImageSource source);

class ScanCustomerScreen extends StatefulWidget {
  const ScanCustomerScreen({
    super.key,
    this.pickImage,
    this.onCustomerSaved,
  });

  final CustomerImagePicker? pickImage;
  final Future<void> Function()? onCustomerSaved;

  @override
  State<ScanCustomerScreen> createState() => _ScanCustomerScreenState();
}

class _ScanCustomerScreenState extends State<ScanCustomerScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _icCtrl = TextEditingController();
  final _licNoCtrl = TextEditingController();
  final _licExpCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  bool _pdpaConsent = false;
  bool _dataReviewed = false;
  bool _scanning = false;
  bool _saving = false;
  bool _ocrVerified = false;
  int _consentVersion = 0;
  MemoryImage? _previewImage;
  String _entryMethod = 'manual_fallback';
  String? _message;
  bool _messageIsError = false;

  @override
  void dispose() {
    _clearPreview();
    _nameCtrl.dispose();
    _icCtrl.dispose();
    _licNoCtrl.dispose();
    _licExpCtrl.dispose();
    _phoneCtrl.dispose();
    _addrCtrl.dispose();
    GeminiOcrService.clearSessionCache();
    super.dispose();
  }

  Future<Uint8List?> _pickImage(ImageSource source) async {
    final injected = widget.pickImage;
    if (injected != null) return injected(source);
    final file = await ImagePicker().pickImage(source: source);
    if (file == null) return null;
    try {
      return await file.readAsBytes();
    } finally {
      await File(file.path).delete();
    }
  }

  Future<void> _scan(ImageSource source) async {
    if (!_pdpaConsent) {
      setState(() {
        _message = 'Confirm customer consent before scanning their document.';
        _messageIsError = true;
      });
      return;
    }

    final consentVersion = _consentVersion;
    try {
      final bytes = await _pickImage(source);
      if (bytes == null ||
          !mounted ||
          !_pdpaConsent ||
          consentVersion != _consentVersion) {
        return;
      }
      setState(() {
        _clearPreview();
        _previewImage = MemoryImage(bytes);
        _scanning = true;
        _message = 'Preparing a private image for Owner review…';
        _messageIsError = false;
      });
      final result =
          await context.read<CustomerDocumentScanService>().scanCustomerId(
                imageBytes: bytes,
                pdpaConsentConfirmed: _pdpaConsent,
              );
      if (!mounted) return;
      final data = result.data;
      if (data != null) {
        if (data.fullName.isNotEmpty) _nameCtrl.text = data.fullName;
        if (data.icOrPassport.isNotEmpty) _icCtrl.text = data.icOrPassport;
        if (data.licenseNumber.isNotEmpty) {
          _licNoCtrl.text = data.licenseNumber;
        }
        if (data.licenseExpiry.isNotEmpty) {
          _licExpCtrl.text = data.licenseExpiry;
        }
        if (data.address.isNotEmpty) _addrCtrl.text = data.address;
      }
      setState(() {
        _scanning = false;
        _ocrVerified = result.success;
        _dataReviewed = false;
        _entryMethod = result.entryMethod;
        _message = result.message;
        _messageIsError = !result.success;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _ocrVerified = false;
        _entryMethod = 'manual_fallback';
        _message =
            'The scan could not be completed. Enter details manually or retry.';
        _messageIsError = true;
      });
    }
  }

  Future<void> _save() async {
    if (_saving || _scanning) return;
    if (!_pdpaConsent) {
      setState(() {
        _message = 'Confirm customer consent before saving their details.';
        _messageIsError = true;
      });
      return;
    }
    if (!_dataReviewed) {
      setState(() {
        _message = 'Review and confirm the customer details before saving.';
        _messageIsError = true;
      });
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    final expiry = DateTime.tryParse(_licExpCtrl.text.trim());
    if (expiry == null) return;

    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await context.read<CustomerRepository>().saveConfirmed(
            CustomerDraft(
              fullName: _nameCtrl.text,
              icOrPassport: _icCtrl.text,
              licenseNumber: _licNoCtrl.text,
              licenseExpiry: expiry,
              phone: _phoneCtrl.text,
              address: _addrCtrl.text,
              ocrVerified: _ocrVerified,
              entryMethod: _entryMethod,
            ),
          );
      if (!mounted) return;
      setState(_clearForm);
      await widget.onCustomerSaved?.call();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message =
            'Customer saved. You can select them in the booking calendar.';
        _messageIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = error is CustomerRepositoryException
            ? error.message
            : 'Could not save this customer. Your form is available to retry.';
        _messageIsError = true;
      });
    }
  }

  void _clearForm() {
    _clearPreview();
    _nameCtrl.clear();
    _icCtrl.clear();
    _licNoCtrl.clear();
    _licExpCtrl.clear();
    _phoneCtrl.clear();
    _addrCtrl.clear();
    _ocrVerified = false;
    _entryMethod = 'manual_fallback';
    _dataReviewed = false;
  }

  void _clearPreview() {
    final image = _previewImage;
    _previewImage = null;
    if (image != null) unawaited(image.evict());
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Customer documents',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text(
              'Only an active Owner can scan or save customer details.',
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _pdpaConsent,
              onChanged: _scanning || _saving
                  ? null
                  : (value) => setState(() {
                        _pdpaConsent = value ?? false;
                        if (!_pdpaConsent) {
                          _consentVersion++;
                          _clearPreview();
                        }
                      }),
              title: const Text('Customer consent confirmed'),
              subtitle: const Text(
                'Consent is required before a document image is sent for scanning or customer details are saved.',
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _dataReviewed,
              onChanged: _saving || _scanning
                  ? null
                  : (value) => setState(() => _dataReviewed = value ?? false),
              title: const Text('I reviewed and confirm these details'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _scanning || _saving
                      ? null
                      : () => _scan(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('Scan with camera'),
                ),
                OutlinedButton.icon(
                  onPressed: _scanning || _saving
                      ? null
                      : () => _scan(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Choose image'),
                ),
              ],
            ),
            if (_previewImage != null) ...[
              const SizedBox(height: 12),
              Text('Selected document',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                height: 180,
                child: Image(
                  image: _previewImage!,
                  fit: BoxFit.contain,
                  semanticLabel: 'Selected customer document',
                  errorBuilder: (context, error, stackTrace) =>
                      const Center(child: Text('Image preview unavailable.')),
                ),
              ),
            ],
            if (_scanning) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              const Text('Scanning… manual entry remains available below.'),
            ],
            if (_message != null) ...[
              const SizedBox(height: 10),
              Text(
                _message!,
                style: TextStyle(
                  color: _messageIsError
                      ? Theme.of(context).colorScheme.error
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 14),
            _field('Full name', _nameCtrl, requiredField: true),
            _field('IC / Passport number', _icCtrl, requiredField: true),
            _field('Licence number', _licNoCtrl, requiredField: true),
            _field(
              'Licence expiry (YYYY-MM-DD)',
              _licExpCtrl,
              requiredField: true,
              validator: (value) => DateTime.tryParse(value ?? '') == null
                  ? 'Enter a valid expiry date.'
                  : null,
            ),
            _field('Phone number', _phoneCtrl, requiredField: true),
            _field('Address', _addrCtrl, maxLines: 2),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving || _scanning ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: const Text('Review and save customer'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    bool requiredField = false,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        maxLines: maxLines,
        decoration: InputDecoration(
            labelText: label, border: const OutlineInputBorder()),
        onChanged: (_) {
          if (_dataReviewed) setState(() => _dataReviewed = false);
        },
        validator: validator ??
            (requiredField
                ? (value) => value == null || value.trim().isEmpty
                    ? 'Enter $label.'
                    : null
                : null),
      ),
    );
  }
}
