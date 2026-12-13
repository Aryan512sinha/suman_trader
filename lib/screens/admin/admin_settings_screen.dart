import 'package:material_ui/material_ui.dart';

import '../../design/st_widgets.dart';
import '../../theme/app_colors.dart';
import '../../widgets/staff_accounts_card.dart';
import '../../services/admin_auth_service.dart';
import 'shop_details_screen.dart';

/// Change username / password and log out. Session stays active on success.
class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  final _auth = AdminAuthService();

  final _userPassController = TextEditingController();
  final _newUsernameController = TextEditingController();

  final _currentPassController = TextEditingController();
  final _newPassController = TextEditingController();
  final _confirmPassController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _busy = false;

  @override
  void dispose() {
    _userPassController.dispose();
    _newUsernameController.dispose();
    _currentPassController.dispose();
    _newPassController.dispose();
    _confirmPassController.dispose();
    super.dispose();
  }

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: error ? AppColors.outOfStock : AppColors.darkGreen,
        ),
      );
  }

  Future<void> _changeUsername() async {
    setState(() => _busy = true);
    try {
      await _auth.changeUsername(
        currentPassword: _userPassController.text,
        newUsername: _newUsernameController.text,
      );
      if (!mounted) return;
      _userPassController.clear();
      _newUsernameController.clear();
      _snack('Username updated');
    } on AdminAuthException catch (e) {
      if (mounted) _snack(e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePassword() async {
    setState(() => _busy = true);
    try {
      await _auth.changePassword(
        currentPassword: _currentPassController.text,
        newPassword: _newPassController.text,
        confirmPassword: _confirmPassController.text,
      );
      if (!mounted) return;
      _currentPassController.clear();
      _newPassController.clear();
      _confirmPassController.clear();
      _snack('Password updated');
    } on AdminAuthException catch (e) {
      if (mounted) _snack(e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field({
    required String label,
    required TextEditingController controller,
    bool obscure = false,
    VoidCallback? onToggle,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          obscureText: obscure,
          keyboardType: keyboardType,
          decoration: InputDecoration(
            suffixIcon: onToggle == null
                ? null
                : IconButton(
                    tooltip: obscure ? 'Show' : 'Hide',
                    onPressed: onToggle,
                    icon: Icon(
                      obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: AppColors.muted,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: const STHeader(
        eyebrow: 'Admin',
        showBack: true,
        title: 'Settings',
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const STSectionLabel('Account'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Change username',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  _field(
                    label: 'Current password',
                    controller: _userPassController,
                    obscure: _obscureCurrent,
                    onToggle: () =>
                        setState(() => _obscureCurrent = !_obscureCurrent),
                  ),
                  _field(
                    label: 'New username',
                    controller: _newUsernameController,
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _changeUsername,
                    child: const Text('Update username'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Change password',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  _field(
                    label: 'Current password',
                    controller: _currentPassController,
                    obscure: _obscureCurrent,
                    onToggle: () =>
                        setState(() => _obscureCurrent = !_obscureCurrent),
                  ),
                  _field(
                    label: 'New password',
                    controller: _newPassController,
                    obscure: _obscureNew,
                    onToggle: () => setState(() => _obscureNew = !_obscureNew),
                  ),
                  _field(
                    label: 'Confirm new password',
                    controller: _confirmPassController,
                    obscure: _obscureConfirm,
                    onToggle: () =>
                        setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _changePassword,
                    child: const Text('Update password'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const STSectionLabel('Staff'),
          const SizedBox(height: 8),
          const StaffAccountsCard(),
          const SizedBox(height: 20),
          const STSectionLabel('Shop details'),
          const SizedBox(height: 8),
          STCard(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ShopDetailsScreen()),
            ),
            child: const Row(
              children: [
                Icon(Icons.storefront_outlined),
                SizedBox(width: 12),
                Expanded(child: Text('Edit shop details')),
                Icon(Icons.chevron_right),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
