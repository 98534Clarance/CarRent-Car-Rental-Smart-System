import 'package:supabase_flutter/supabase_flutter.dart';

String safeProfileVerificationDiagnostic(Object error) {
  if (error is PostgrestException) {
    final code = error.code;
    final validCode = code != null &&
        RegExp(r'^(?:[0-9A-Z]{5}|PGRST[0-9]{3})$').hasMatch(code);
    return 'PROFILE VERIFICATION ERROR: ${validCode ? code : 'code unavailable'}';
  }

  return 'PROFILE VERIFICATION ERROR: ${error.runtimeType}';
}
