import '../../design/st_tokens.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/st_widgets.dart';
import '../../design/st_theme.dart';
import '../../theme/app_colors.dart';
import '../../services/admin_auth_service.dart';
import '../../widgets/auth_text_field.dart';
import '../../widgets/recovery_code_dialog.dart';

/// Forgot-password flow: verify username + recovery code, set a new password,
/// then display a freshly generated recovery code.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _auth = AdminAuthService();

  final _usernameController = TextEditingController();
  final _recoveryController = TextEditingController();
  final _newPassController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _busy = false;

  String? _error;

  @override
  void dispose() {
    _usernameController.dispose();
    _recoveryController.dispose();
    _newPassController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final newPassword = _newPassController.text;
    final confirmError = AdminAuthService.validateConfirmation(
        newPassword, _confirmController.text);
    if (confirmError != null) {
      setState(() {
        _error = confirmError;
        _busy = false;
      });
      return;
    }

    try {
      final newCode = await _auth.resetPassword(
        username: _usernameController.text,
        recoveryCode: _recoveryController.text,
        newPassword: newPassword,
      );
      if (!mounted) return;
      await showRecoveryCodeDialog(context,
          code: newCode, title: 'New recovery code');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('Password reset. Please log in.'),
            backgroundColor: AppColors.darkGreen,
          ),
        );
      Navigator.of(context).pop();
    } on AdminAuthException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: STTheme.light,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.cream,
          appBar: const STHeader(
            eyebrow: 'Admin',
            showBack: true,
            showLogout: false,
            title: 'Forgot password',
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Enter your username and the recovery code you saved, then '
                    'choose a new password.',
                    style:
                        TextStyle(color: AppColors.textOnCream, fontSize: 13),
                  ),
                  const SizedBox(height: 20),
                  AuthTextField(
                    label: 'Username',
                    controller: _usernameController,
                  ),
                  const SizedBox(height: 16),
                  AuthTextField(
                    label: 'Recovery code',
                    controller: _recoveryController,
                  ),
                  const SizedBox(height: 16),
                  AuthTextField(
                    label: 'New password',
                    controller: _newPassController,
                    obscureText: _obscureNew,
                    suffixIcon: AuthVisibilityToggle(
                      obscure: _obscureNew,
                      onToggle: () =>
                          setState(() => _obscureNew = !_obscureNew),
                    ),
                  ),
                  const SizedBox(height: 16),
                  AuthTextField(
                    label: 'Confirm new password',
                    controller: _confirmController,
                    obscureText: _obscureConfirm,
                    suffixIcon: AuthVisibilityToggle(
                      obscure: _obscureConfirm,
                      onToggle: () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.error_outline,
                            color: AppColors.authError, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_error!,
                              style: const TextStyle(
                                  color: AppColors.authError, fontSize: 13)),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.darkGreen,
                      foregroundColor: STTokens.surface,
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(_busy ? 'Resetting...' : 'Reset password'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
