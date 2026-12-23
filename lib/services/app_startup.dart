import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

typedef SupabaseInitializer = Future<SupabaseClient> Function(
  SupabaseConfig config,
);

Future<SupabaseClient> initializeSupabase(SupabaseConfig config) async {
  final supabase = await Supabase.initialize(
    url: config.url,
    // Keep compatibility with older supported supabase_flutter 2.x versions.
    // ignore: deprecated_member_use
    anonKey: config.clientKey,
    debug: false,
  );
  return supabase.client;
}

class AppStartup extends ChangeNotifier {
  AppStartup({
    SupabaseConfig Function()? loadConfig,
    SupabaseInitializer? initialize,
  })  : _loadConfig = loadConfig ?? SupabaseConfig.fromEnvironment,
        _initialize = initialize ?? initializeSupabase;

  final SupabaseConfig Function() _loadConfig;
  final SupabaseInitializer _initialize;
  Future<void>? _startFuture;
  bool _disposed = false;
  SupabaseClient? _client;
  String? _errorMessage;

  SupabaseClient? get client => _client;
  String? get errorMessage => _errorMessage;

  Future<void> start() => _startFuture ??= _start();

  Future<void> _start() async {
    try {
      final config = _loadConfig();
      _client = await _initialize(config);
    } on SupabaseConfigurationException catch (error) {
      _errorMessage = error.message;
    } on Exception catch (error) {
      debugPrint('Supabase initialization failed (${error.runtimeType}).');
      _errorMessage =
          'Unable to initialize Supabase. Check your configuration and restart.';
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
