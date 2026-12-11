import 'package:material_ui/material_ui.dart';

import 'sync_service.dart';

/// Shared pull-to-refresh / sync-button behaviour for list screens.
///
/// Provides [_syncing], [snack] and [syncAndReload] so staff and admin
/// screens reuse the same logic instead of copying it.
mixin SyncAndReloadMixin<T extends StatefulWidget> on State<T> {
  bool _syncing = false;

  bool get syncing => _syncing;

  void snack(String msg, {bool error = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor:
            error ? const Color(0xFFB3261E) : const Color(0xFF0F4D3A),
        duration: const Duration(seconds: 5),
      ));
  }

  /// Runs a full sync (push, then pull) then calls [reload] to refresh the
  /// screen's data from the local DB. Shows a SnackBar on success or failure.
  /// Overlapping syncs are blocked by [SyncService.instance.sync] itself
  /// (it returns a busy result if a sync is already running).
  Future<void> syncAndReload(
    Future<void> Function() reload, {
    bool waitForCurrent = false,
  }) async {
    setState(() => _syncing = true);
    try {
      final result =
          await SyncService.instance.sync(waitForCurrent: waitForCurrent);
      if (result.isOk) {
        snack('Sync complete');
      } else {
        snack(result.message, error: true);
      }
    } catch (e) {
      snack('Sync failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _syncing = false);
      await reload();
    }
  }
}
