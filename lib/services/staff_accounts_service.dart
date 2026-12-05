import 'package:supabase_flutter/supabase_flutter.dart';

class StaffAccount {
  final String id;
  final String username;
  final bool disabled;
  StaffAccount({required this.id, required this.username, required this.disabled});
}

class StaffAccountsService {
  final SupabaseClient? _c;
  StaffAccountsService([SupabaseClient? c]) : _c = c ?? _safeClient();

  static SupabaseClient? _safeClient() {
    try {
      if (Supabase.instance.isInitialized) return Supabase.instance.client;
    } catch (_) {}
    return null;
  }

  Future<List<StaffAccount>> list() async {
    final c = _c;
    if (c == null) return [];
    final rows = await c.from('profiles').select('id, username, disabled').eq('role', 'staff');
    return (rows as List).map((r) => StaffAccount(id: r['id'], username: r['username'], disabled: r['disabled'] == true)).toList();
  }

  Future<String?> create(String username, String password) async {
    final c = _c;
    if (c == null) return 'not_signed_in';
    try {
      await c.functions.invoke('manage-staff', body: {'action': 'create', 'username': username, 'password': password});
      return null;
    } catch (e) {
      return _map(e);
    }
  }

  Future<String?> resetPassword(String userId, String password) async {
    final c = _c;
    if (c == null) return 'not_signed_in';
    try {
      await c.functions.invoke('manage-staff', body: {'action': 'reset_password', 'user_id': userId, 'password': password});
      return null;
    } catch (e) {
      return _map(e);
    }
  }

  Future<String?> setDisabled(String userId, bool disabled) async {
    final c = _c;
    if (c == null) return 'not_signed_in';
    try {
      await c.functions.invoke('manage-staff', body: {'action': 'set_disabled', 'user_id': userId, 'disabled': disabled});
      return null;
    } catch (e) {
      return _map(e);
    }
  }

  String _map(Object e) {
    final s = e.toString().toLowerCase();
    if (s.contains('socket') || s.contains('host lookup') || s.contains('timeout')) return 'offline';
    if (s.contains('username_taken')) return 'username_taken';
    if (s.contains('bad_username')) return 'bad_username';
    if (s.contains('weak_password')) return 'weak_password';
    if (s.contains('admin_only')) return 'admin_only';
    if (s.contains('not_signed_in')) return 'not_signed_in';
    return 'other';
  }
}