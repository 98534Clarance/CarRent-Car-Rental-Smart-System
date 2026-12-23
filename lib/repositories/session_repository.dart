import 'package:supabase_flutter/supabase_flutter.dart';

abstract class SessionRepository {
  Session? get currentSession;
  Stream<Session?> get sessionChanges;
}

class SupabaseSessionRepository implements SessionRepository {
  SupabaseSessionRepository(this._auth);

  final GoTrueClient _auth;

  @override
  Session? get currentSession => _auth.currentSession;

  @override
  Stream<Session?> get sessionChanges =>
      _auth.onAuthStateChange.map((state) => state.session);
}
