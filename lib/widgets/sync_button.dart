import '../design/st_tokens.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/sync_service.dart';

class SyncButton extends StatefulWidget {
  const SyncButton(
      {super.key, this.color, this.onDone, this.onSync, this.busy = false});

  final Color? color;
  final VoidCallback? onSync;

  /// Reload the stock list after a sync (same function pull-to-refresh uses).
  final Future<void> Function()? onDone;

  /// External busy state (e.g. pull-to-refresh) that also disables the button.
  final bool busy;

  @override
  State<SyncButton> createState() => _SyncButtonState();
}

class _SyncButtonState extends State<SyncButton> {
  bool _busy = false;

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: error ? STTokens.danger : STTokens.primary,
        duration: const Duration(seconds: 5),
      ));
  }

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      debugPrint('[sync] manual start');
      // sync() never throws: it returns a result with a plain message.
      final result = await SyncService.instance.sync();

      // Reload the list even after a partial failure, because some data
      // may still have been received.
      try {
        await widget.onDone?.call();
      } catch (e) {
        debugPrint('[sync] reload after sync failed: $e');
      }

      debugPrint('[sync] manual finished: ${result.status.name}');
      _snack(result.message, error: !result.isOk);
    } catch (e) {
      // Safety net: should not happen, but never leave the button stuck.
      debugPrint('[sync] manual error: $e');
      _snack('Sync failed. Please try again.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBusy = _busy || widget.busy;
    final iconColor =
        widget.color ?? IconTheme.of(context).color ?? STTokens.primary;
    return IconButton(
      tooltip: 'Sync now',
      onPressed: effectiveBusy ? null : widget.onSync ?? _run,
      icon: effectiveBusy
          ? SizedBox(
              width: 20,
              height: 20,
              child:
                  CircularProgressIndicator(strokeWidth: 2, color: iconColor),
            )
          : Icon(Icons.sync, color: iconColor),
    );
  }
}
