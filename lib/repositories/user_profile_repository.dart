import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/user_profile.dart';

abstract class UserProfileRepository {
  Future<UserProfile?> getById(String userId);
}

class SupabaseUserProfileRepository implements UserProfileRepository {
  SupabaseUserProfileRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<UserProfile?> getById(String userId) async {
    final data = await _client
        .from('users')
        .select('id, full_name, email, role, is_active')
        .eq('id', userId)
        .maybeSingle();

    if (data == null) {
      return null;
    }

    return UserProfile.fromJson(data);
  }
}
