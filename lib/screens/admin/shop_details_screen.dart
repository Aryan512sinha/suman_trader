import '../../design/st_tokens.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/st_widgets.dart';
import '../../db/billing_repository.dart';
import '../../models/shop_profile.dart';
import '../../services/phone_number.dart';
import '../../theme/app_colors.dart';

class ShopDetailsScreen extends StatefulWidget {
  const ShopDetailsScreen({super.key});

  @override
  State<ShopDetailsScreen> createState() => _ShopDetailsScreenState();
}

class _ShopDetailsScreenState extends State<ShopDetailsScreen> {
  final BillingRepository _repository = BillingRepository();
  final _formKey = GlobalKey<FormState>();
  final _shopName = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _gstNo = TextEditingController();
  final _email = TextEditingController();
  final _footerNote = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _shopName.dispose();
    _address.dispose();
    _phone.dispose();
    _gstNo.dispose();
    _email.dispose();
    _footerNote.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await _repository.getShopProfile();
      if (!mounted) return;
      _shopName.text = profile?.shopName ?? 'SUMAN TRADERS';
      _address.text = profile?.address ?? '';
      _phone.text = profile?.phone ?? '';
      _gstNo.text = profile?.gstNo ?? '';
      _email.text = profile?.email ?? 'sumantrader12@gmail.com';
      _footerNote.text = profile?.footerNote ?? '';
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showMessage('Could not load shop details: $error');
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() => _saving = true);
    try {
      await _repository.saveShopProfile(
        ShopProfile(
          shopName: _shopName.text,
          address: _address.text,
          phone: _phone.text,
          gstNo: _gstNo.text,
          email: _email.text,
          footerNote: _footerNote.text,
        ),
      );
      if (mounted) _showMessage('Shop details saved.');
    } on ShopProfileSyncException catch (error) {
      if (mounted) {
        _showMessage(
          'Saved on this device, but cloud sync failed: ${error.message}',
        );
      }
    } catch (error) {
      if (mounted) _showMessage('Could not save shop details: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _field(String label, TextEditingController controller,
      {int maxLines = 1, bool phoneNumber = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: controller,
        keyboardType: phoneNumber ? TextInputType.number : null,
        inputFormatters: phoneNumber ? phoneNumberFormatters : null,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: AppColors.surfaceWhite,
          border: const OutlineInputBorder(),
        ),
        validator: phoneNumber
            ? validateOptionalPhone
            : label == 'Shop name'
                ? (value) => value == null || value.trim().isEmpty
                    ? 'Enter a shop name'
                    : null
                : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: const STHeader(
        eyebrow: 'Admin',
        showBack: true,
        title: 'Shop details',
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _field('Shop name', _shopName),
                  _field('Address', _address, maxLines: 3),
                  _field('Phone', _phone, phoneNumber: true),
                  _field('GST number', _gstNo),
                  _field('Email', _email),
                  _field('Footer note', _footerNote, maxLines: 3),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.darkGreen,
                      foregroundColor: STTokens.surface,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: Text(_saving ? 'Saving…' : 'Save details'),
                  ),
                ],
              ),
            ),
    );
  }
}
