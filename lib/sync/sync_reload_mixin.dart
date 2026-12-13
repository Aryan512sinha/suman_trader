import '../design/st_tokens.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'sync_service.dart';

/// Shared pull-to-refresh / sync-button behaviour for list screens.
///
/// Provides [_syncing], [snack] and [syncAndReload] so staff and admin
/// screens reuse the same logic instead of copying it.
mixin SyncAndReloadMixin<T extends StatefulWidget> on State<T> {
  bool _syncing = false;

  Set<String> get syncTables => const {'bangles', 'box_inventory'};

  bool get syncing => _syncing;

  Future<void> refreshLocalThenSync(Future<void> Function() reload) async {
    try {
      await reload();
      if (mounted && !_syncing) {
        unawaited(syncAndReload(reload, localAlreadyLoaded: true));
      }
    } catch (error) {
      snack('Could not refresh: $error', error: true);
    }
  }

  void snack(String msg, {bool error = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: error ? STTokens.danger : STTokens.primary,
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
    bool localAlreadyLoaded = false,
  }) async {
    var needsReload = true;
    setState(() => _syncing = true);
    try {
      final result =
          await SyncService.instance.sync(waitForCurrent: waitForCurrent);
      needsReload = !localAlreadyLoaded ||
          !result.isOk ||
          result.changedTables.any(syncTables.contains);
      if (result.isOk && result.warnings.isEmpty) {
        snack('Sync complete');
      } else {
        snack(result.message, error: true);
      }
    } catch (e) {
      snack('Sync failed: $e', error: true);
    } finally {
      try {
        if (mounted && needsReload) await reload();
      } catch (error) {
        snack('Could not refresh: $error', error: true);
      } finally {
        if (mounted) setState(() => _syncing = false);
      }
    }
  }
}
