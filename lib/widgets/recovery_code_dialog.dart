import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/st_theme.dart';
import '../theme/app_colors.dart';

/// Shows a one-time recovery code with a Copy button and a confirmation action.
/// Resolves to true once the user confirms they have saved it.
Future<bool> showRecoveryCodeDialog(
  BuildContext context, {
  required String code,
  String title = 'Recovery code',
}) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => Theme(
      data: STTheme.light,
      child: _RecoveryCodeDialog(code: code, title: title),
    ),
  );
  return saved ?? false;
}

class _RecoveryCodeDialog extends StatefulWidget {
  const _RecoveryCodeDialog({required this.code, required this.title});
  final String code;
  final String title;

  @override
  State<_RecoveryCodeDialog> createState() => _RecoveryCodeDialogState();
}

class _RecoveryCodeDialogState extends State<_RecoveryCodeDialog> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      backgroundColor: AppColors.cream,
      icon: const Icon(Icons.key, color: AppColors.gold, size: 28),
      title: Text(widget.title, style: textTheme.titleMedium),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Save this code somewhere safe. You will need it to reset your '
            'password. It is shown only once.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            decoration: BoxDecoration(
              color: AppColors.darkGreen,
              borderRadius: BorderRadius.circular(14),
            ),
            child: SelectableText(
              widget.code,
              textAlign: TextAlign.center,
              style: textTheme.titleLarge?.copyWith(
                color: AppColors.gold,
                letterSpacing: 4,
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: widget.code));
              if (mounted) setState(() => _copied = true);
            },
            icon: Icon(_copied ? Icons.check : Icons.copy, size: 18),
            label: Text(_copied ? 'Copied' : 'Copy code'),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('I have saved it'),
        ),
      ],
    );
  }
}
