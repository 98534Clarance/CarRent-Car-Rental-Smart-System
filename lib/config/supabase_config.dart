import 'dart:convert';

class SupabaseConfigurationException implements Exception {
  const SupabaseConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SupabaseConfig {
  SupabaseConfig({required String url, required String clientKey})
      : url = _validateUrl(url),
        clientKey = _validateClientKey(clientKey);

  factory SupabaseConfig.fromEnvironment() => SupabaseConfig(
        url: const String.fromEnvironment('SUPABASE_URL'),
        clientKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
      );

  final String url;
  final String clientKey;

  static String _validateUrl(String value) {
    final uri = Uri.tryParse(value);
    final local = uri != null &&
        (uri.host == 'localhost' ||
            uri.host == '127.0.0.1' ||
            uri.host == '[::1]');
    if (value.isEmpty ||
        value != value.trim() ||
        uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'https' && !(local && uri.scheme == 'http'))) {
      throw const SupabaseConfigurationException(
        'SUPABASE_URL must be a valid HTTPS URL (HTTP is allowed for localhost).',
      );
    }
    return value;
  }

  static String _validateClientKey(String value) {
    final publishableKey =
        RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$').hasMatch(value);
    if (publishableKey || _isLegacyAnonKey(value)) return value;
    throw const SupabaseConfigurationException(
      'SUPABASE_ANON_KEY must be a valid anonymous or publishable client key; '
      'never use a service-role or secret key.',
    );
  }

  static bool _isLegacyAnonKey(String value) {
    final parts = value.split('.');
    if (parts.length != 3 ||
        parts.any((part) => !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(part))) {
      return false;
    }
    try {
      final payload = jsonDecode(utf8.decode(base64Url.decode(
        base64Url.normalize(parts[1]),
      )));
      return payload is Map<String, dynamic> && payload['role'] == 'anon';
    } on FormatException {
      return false;
    }
  }
}
