import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../repositories/create_runner_repository.dart';
import '../repositories/session_repository.dart';
import '../repositories/user_profile_repository.dart';
import '../theme/app_theme.dart';

class CreateRunnerScreen extends StatefulWidget {
  const CreateRunnerScreen({super.key});

  @override
  State<CreateRunnerScreen> createState() => _CreateRunnerScreenState();
}

class _CreateRunnerScreenState extends State<CreateRunnerScreen> {
  static const _profileTimeout = Duration(seconds: 20);

  final _formKey = GlobalKey<FormState>();
  final _fullNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _isSubmitting = false;
  Future<bool>? _ownerAccess;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ownerAccess != null) return;

    final session = context.read<SessionRepository>().currentSession;
    if (session == null) {
      _ownerAccess = Future.value(false);
      return;
    }

    _ownerAccess = _verifyOwnerAccess(
      context.read<UserProfileRepository>(),
      session.user.id,
    );
  }

  Future<bool> _verifyOwnerAccess(
    UserProfileRepository profiles,
    String userId,
  ) async {
    try {
      final profile = await profiles.getById(userId).timeout(_profileTimeout);
      return profile?.id == userId &&
          profile?.role == 'owner' &&
          profile?.isActive == true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);
    try {
      await context.read<CreateRunnerRepository>().createRunner(
            fullName: _fullNameCtrl.text.trim(),
            email: _emailCtrl.text.trim(),
            password: _passwordCtrl.text,
            phone:
                _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
          );

      if (!mounted) return;
      _formKey.currentState?.reset();
      _fullNameCtrl.clear();
      _emailCtrl.clear();
      _passwordCtrl.clear();
      _phoneCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Runner account created successfully.')),
      );
    } on RunnerCleanupFailure {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Runner creation failed. Account cleanup could not be confirmed. '
            'Please contact the administrator before retrying with this email.',
          ),
        ),
      );
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to create Runner account. Please try again.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _ownerAccess,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            backgroundColor: AppColors.bgSurface,
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.data != true) {
          return Scaffold(
            backgroundColor: AppColors.bgSurface,
            appBar: AppBar(backgroundColor: AppColors.bgSurface),
            body: const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Only an active Owner can create Runner accounts.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }

        return _buildForm();
      },
    );
  }

  Widget _buildForm() {
    return Scaffold(
      backgroundColor: AppColors.bgSurface,
      appBar: AppBar(
        backgroundColor: AppColors.bgSurface,
        title: const Text(
          'Create Runner Account',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            _inputField(
              'Full Name *',
              _fullNameCtrl,
              validator: (value) =>
                  value == null || value.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 12),
            _inputField(
              'Email *',
              _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              validator: (value) {
                final email = value?.trim() ?? '';
                if (email.isEmpty) return 'Required';
                if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
                  return 'Enter a valid email address';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            _inputField(
              'Password *',
              _passwordCtrl,
              obscureText: true,
              validator: (value) {
                if (value == null || value.isEmpty) return 'Required';
                if (value.length < 8) {
                  return 'Password must be at least 8 characters';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            _inputField(
              'Phone Number',
              _phoneCtrl,
              keyboardType: TextInputType.phone,
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(25),
                  ),
                ),
                onPressed: _isSubmitting ? null : _submit,
                child: _isSubmitting
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Create Runner',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inputField(
    String label,
    TextEditingController controller, {
    String? Function(String?)? validator,
    TextInputType keyboardType = TextInputType.text,
    bool obscureText = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF44545F),
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          enabled: !_isSubmitting,
          keyboardType: keyboardType,
          obscureText: obscureText,
          validator: validator,
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppColors.border),
            ),
          ),
        ),
      ],
    );
  }
}
