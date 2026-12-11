import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _green = Color(0xFF0F4D3A);
const _ink = Color(0xFF1F1F1A);
const _muted = Color(0xFF6B6B5E);
const _border = Color(0xFFE6DDC4);
const _red = Color(0xFFB3261E);

class StaffMember {
  final String id;
  final String username;
  final bool disabled;
  const StaffMember(this.id, this.username, this.disabled);
}

String staffErrorMessage(Object e) {
  if (e is FunctionException) {
    final d = e.details;
    final code = d is Map ? d['error']?.toString() : null;
    switch (code) {
      case 'username_taken':
        return 'That username is already used.';
      case 'bad_username':
        return 'Username: 3 to 20 letters, digits, dot, dash or underscore.';
      case 'weak_password':
        return 'Password must be at least 6 characters.';
      case 'admin_only':
        return 'Only the admin can do this.';
      case 'not_signed_in':
        return 'Please log in again.';
      case 'not_a_staff_account':
        return 'That is not a staff account.';
    }
    return 'Something went wrong, try again.';
  }
  final s = e.toString().toLowerCase();
  if (e is SocketException ||
      s.contains('socketexception') ||
      s.contains('host lookup') ||
      s.contains('clientexception') ||
      s.contains('timeout') ||
      s.contains('authretryablefetchexception')) {
    return 'Needs internet. Check your connection and try again.';
  }
  return 'Something went wrong, try again.';
}

InputDecoration _dec(String label) => InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: _muted),
      filled: true,
      fillColor: Colors.white,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFC9A24B), width: 2),
      ),
    );

final _greenButton = FilledButton.styleFrom(
  backgroundColor: _green,
  foregroundColor: Colors.white,
  minimumSize: const Size.fromHeight(52),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
);

class StaffAccountsCard extends StatefulWidget {
  const StaffAccountsCard({super.key});

  @override
  State<StaffAccountsCard> createState() => _StaffAccountsCardState();
}

class _StaffAccountsCardState extends State<StaffAccountsCard> {
  List<StaffMember> _staff = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await Supabase.instance.client
          .from('profiles')
          .select('id, username, disabled')
          .eq('role', 'staff')
          .order('username');
      _staff = rows
          .map<StaffMember>((r) => StaffMember(
                r['id'] as String,
                r['username'] as String,
                (r['disabled'] as bool?) ?? false,
              ))
          .toList();
    } catch (e) {
      _error = staffErrorMessage(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _snack(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? _red : _green,
    ));
  }

  Future<void> _run(Map<String, dynamic> body, String okMsg) async {
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.functions.invoke('manage-staff', body: body);
      if (!mounted) return;
      _snack(okMsg);
      await _load();
    } catch (e) {
      if (!mounted) return;
      _snack(staffErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<({String user, String pass})?> _credentialsDialog(
      {required String title, String? fixedUser}) async {
    final user = TextEditingController(text: fixedUser ?? '');
    final pass = TextEditingController();
    var hide = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: Colors.white,
          title: Text(title, style: const TextStyle(color: _ink)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (fixedUser == null) ...[
                TextField(
                  controller: user,
                  style: const TextStyle(color: _ink),
                  cursorColor: _green,
                  decoration: _dec('Username'),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: pass,
                obscureText: hide,
                style: const TextStyle(color: _ink),
                cursorColor: _green,
                decoration: _dec('Password').copyWith(
                  suffixIcon: IconButton(
                    icon: Icon(hide ? Icons.visibility_off : Icons.visibility,
                        color: _muted),
                    onPressed: () => setD(() => hide = !hide),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: _muted)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _green),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return null;
    return (user: user.text.trim().toLowerCase(), pass: pass.text);
  }

  Future<void> _add() async {
    final c = await _credentialsDialog(title: 'Add staff');
    if (c == null) return;
    if (!RegExp(r'^[a-z0-9._-]{3,20}$').hasMatch(c.user)) {
      _snack('Username: 3 to 20 letters, digits, dot, dash or underscore.',
          error: true);
      return;
    }
    if (c.pass.length < 6) {
      _snack('Password must be at least 6 characters.', error: true);
      return;
    }
    await _run({'action': 'create', 'username': c.user, 'password': c.pass},
        'Staff account created');
  }

  Future<void> _reset(StaffMember m) async {
    final c = await _credentialsDialog(
        title: 'New password for ${m.username}', fixedUser: m.username);
    if (c == null) return;
    if (c.pass.length < 6) {
      _snack('Password must be at least 6 characters.', error: true);
      return;
    }
    await _run({'action': 'reset_password', 'user_id': m.id, 'password': c.pass},
        'Password changed');
  }

  Future<void> _toggle(StaffMember m) async {
    final disable = !m.disabled;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(disable ? 'Disable ${m.username}?' : 'Enable ${m.username}?',
            style: const TextStyle(color: _ink)),
        content: Text(
          disable
              ? 'They will be signed out soon and cannot sign in again.'
              : 'They will be able to sign in again.',
          style: const TextStyle(color: _muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: _muted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _green),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(disable ? 'Disable' : 'Enable'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run({'action': 'set_disabled', 'user_id': m.id, 'disabled': disable},
        disable ? 'Account disabled' : 'Account enabled');
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Staff accounts',
                    style: TextStyle(
                        color: _ink, fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              if (_loading || _busy)
                const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: _green)),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh, color: _green),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_error!, style: const TextStyle(color: _red)),
            )
          else if (!_loading && _staff.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('No staff accounts yet',
                  style: TextStyle(color: _muted)),
            ),
          for (final m in _staff)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(m.username,
                        style: const TextStyle(color: _ink, fontSize: 16)),
                  ),
                  if (m.disabled)
                    const Padding(
                      padding: EdgeInsets.only(right: 4),
                      child: Text('Disabled',
                          style: TextStyle(
                              color: _red, fontWeight: FontWeight.w600)),
                    ),
                  PopupMenuButton<String>(
                    color: Colors.white,
                    icon: const Icon(Icons.more_vert, color: _muted),
                    onSelected: (v) => v == 'reset' ? _reset(m) : _toggle(m),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                          value: 'reset',
                          child: Text('Reset password',
                              style: TextStyle(color: _ink))),
                      PopupMenuItem(
                          value: 'toggle',
                          child: Text(m.disabled ? 'Enable' : 'Disable',
                              style: const TextStyle(color: _ink))),
                    ],
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: _greenButton,
            onPressed: _busy ? null : _add,
            icon: const Icon(Icons.add),
            label: const Text('Add staff'),
          ),
        ],
      ),
    );
  }
}