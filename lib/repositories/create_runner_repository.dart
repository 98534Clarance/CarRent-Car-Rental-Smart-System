import 'package:supabase_flutter/supabase_flutter.dart';

class RunnerCleanupFailure implements Exception {
  const RunnerCleanupFailure();
}

class CreateRunnerRepository {
  CreateRunnerRepository(this._client);

  final SupabaseClient _client;

  Future<void> createRunner({
    required String fullName,
    required String email,
    required String password,
    String? phone,
  }) async {
    final FunctionResponse response;
    try {
      response = await _client.functions.invoke(
        'create-runner',
        body: {
          'full_name': fullName.trim(),
          'email': email.trim(),
          'password': password,
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        },
      );
    } on FunctionException catch (error) {
      final details = error.details;
      if (error.status == 500 &&
          details is Map<String, dynamic> &&
          details['code'] == 'runner_cleanup_failed') {
        throw const RunnerCleanupFailure();
      }
      rethrow;
    }

    if (response.status != 201) {
      throw Exception('Runner account creation failed.');
    }
  }
}
