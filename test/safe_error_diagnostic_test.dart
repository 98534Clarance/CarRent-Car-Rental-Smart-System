import 'package:carrent_smart_system/services/safe_error_diagnostic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('keeps safe PostgREST codes in profile diagnostics', () {
    for (final code in ['42P17', 'PGRST301']) {
      expect(
        safeProfileVerificationDiagnostic(
          PostgrestException(message: 'private detail', code: code),
        ),
        'PROFILE VERIFICATION ERROR: $code',
      );
    }
  });

  test('hides untrusted PostgREST codes and error details', () {
    final diagnostic = safeProfileVerificationDiagnostic(
      const PostgrestException(
        message: 'private message',
        details: 'private details',
        code: 'private-token-or-identifier',
      ),
    );

    expect(diagnostic, 'PROFILE VERIFICATION ERROR: code unavailable');
    expect(diagnostic, isNot(contains('private')));
  });

  test('reports only the runtime type of other errors', () {
    final diagnostic = safeProfileVerificationDiagnostic(
      StateError('private error detail'),
    );

    expect(diagnostic, 'PROFILE VERIFICATION ERROR: StateError');
    expect(diagnostic, isNot(contains('private')));
  });
}
