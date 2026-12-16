import '../design/st_tokens.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _green = STTokens.primary;
const _ink = STTokens.ink;
const _muted = STTokens.inkSoft;
const _border = STTokens.line;
const _red = STTokens.danger;

class StaffMember {
  final String id;
  final String username;
  final bool disabled;
  final String? displayName;
  const StaffMember(this.id, this.username, this.disabled, this.displayName);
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
      case 'profile_lookup_failed':
        return 'Could not verify the staff profile. Check the server configuration.';
      case 'profile_update_failed':
      case 'auth_update_failed':
        return 'Could not save the entire change. Refresh the list before retrying.';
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
      fillColor: STTokens.surface,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: STTokens.accent, width: 2),
      ),
    );

final _greenButton = FilledButton.styleFrom(
  backgroundColor: _green,
  foregroundColor: STTokens.surface,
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
          .select()
          .eq('role', 'staff')
          .isFilter('deleted_at', null)
          .order('username');
      _staff = rows
          .map<StaffMember>((r) => StaffMember(
                r['id'] as String,
                r['username'] as String,
                (r['disabled'] as bool?) ?? false,
                r['display_name'] as String?,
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
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.functions
          .invoke('manage-staff', body: body);
      if (!mounted) return;
      _snack(okMsg);
      await _load();
    } catch (e) {
      if (!mounted) return;
      _snack(staffErrorMessage(e), error: true);
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([StaffMember? member]) async {
    final saved = await showDialog<
        ({String username, String displayName, String password})>(
      context: context,
      builder: (_) => _StaffEditor(member: member),
    );
    if (saved == null || !mounted) return;
    await _run({
      'action': member == null ? 'create' : 'edit',
      if (member != null) 'user_id': member.id,
      'username': saved.username,
      'display_name': saved.displayName,
      if (saved.password.isNotEmpty) 'password': saved.password,
    }, member == null ? 'Staff account created' : 'Staff account updated');
  }

  Future<void> _delete(StaffMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${member.username}?'),
        content: const Text(
            'This removes their sign-in access. Existing inventory and billing history are kept.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
        {'action': 'delete', 'user_id': member.id}, 'Staff account deleted');
  }

  Future<void> _toggle(StaffMember m) async {
    final disable = !m.disabled;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: STTokens.surface,
        title: Text(
            disable ? 'Disable ${m.username}?' : 'Enable ${m.username}?',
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
        color: STTokens.surface,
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
                        color: _ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
              ),
              if (_loading || _busy)
                const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: _green)),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _loading || _busy ? null : _load,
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
                    child: Text(
                        m.displayName == null
                            ? m.username
                            : '${m.displayName} · ${m.username}',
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
                    color: STTokens.surface,
                    icon: const Icon(Icons.more_vert, color: _muted),
                    enabled: !_loading && !_busy,
                    onSelected: (v) {
                      switch (v) {
                        case 'edit':
                          _edit(m);
                        case 'delete':
                          _delete(m);
                        case 'toggle':
                          _toggle(m);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit', style: TextStyle(color: _ink))),
                      const PopupMenuItem(
                          value: 'delete', child: Text('Delete')),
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
            onPressed: _busy || _loading ? null : () => _edit(),
            icon: const Icon(Icons.add),
            label: const Text('Add staff'),
          ),
        ],
      ),
    );
  }
}

class _StaffEditor extends StatefulWidget {
  const _StaffEditor({this.member});
  final StaffMember? member;

  @override
  State<_StaffEditor> createState() => _StaffEditorState();
}

class _StaffEditorState extends State<_StaffEditor> {
  final _form = GlobalKey<FormState>();
  late final _username = TextEditingController(text: widget.member?.username);
  late final _displayName =
      TextEditingController(text: widget.member?.displayName);
  final _password = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _username.dispose();
    _displayName.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text(widget.member == null ? 'Add staff' : 'Edit staff'),
        content: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: _username,
              decoration: _dec('Username'),
              validator: (value) => RegExp(r'^[a-z0-9._-]{3,20}$')
                      .hasMatch((value ?? '').trim().toLowerCase())
                  ? null
                  : 'Use 3–20 letters, digits, dots, dashes, or underscores.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _displayName,
              decoration: _dec('Display name'),
              validator: (value) => (value ?? '').trim().length > 80
                  ? 'Use 80 characters or fewer.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: _obscure,
              decoration: _dec(widget.member == null
                      ? 'Password'
                      : 'New password (optional)')
                  .copyWith(
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Show password' : 'Hide password',
                  icon:
                      Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (value) =>
                  widget.member != null && (value ?? '').isEmpty
                      ? null
                      : ((value ?? '').length < 6
                          ? 'Enter at least 6 characters.'
                          : null),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(context, (
                username: _username.text.trim().toLowerCase(),
                displayName: _displayName.text.trim(),
                password: _password.text,
              ));
            },
            child: const Text('Save'),
          ),
        ],
      );
}
