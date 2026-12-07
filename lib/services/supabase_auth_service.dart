import 'package:supabase_flutter/supabase_flutter.dart';

String usernameToEmail(String username) => '${username.trim().toLowerCase()}@sumantraders.app';

class SupabaseAuthService {
  SupabaseClient get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      throw StateError('Supabase not initialized');
    }
  }

  Future<AuthResponse> signIn(String username, String password) =>
      _client.auth.signInWithPassword(email: usernameToEmail(username), password: password);

  Future<AuthResponse> signUp(String username, String password) =>
      _client.auth.signUp(email: usernameToEmail(username), password: password);

  Future<void> signOut() => _client.auth.signOut();

  String? get currentUserId => _client.auth.currentUser?.id;

  Future<String?> currentRole() async {
    final uid = currentUserId;
    if (uid == null) return null;
    final row = await _client.from('profiles').select('role').eq('id', uid).maybeSingle();
    return row?['role'] as String?;
  }
}