import 'package:material_ui/material_ui.dart';

enum SyncStatus { synced, syncing, offline, failed }

class SyncStatusChip extends StatelessWidget {
  const SyncStatusChip({super.key, this.status = SyncStatus.synced});

  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      SyncStatus.synced => 'Synced',
      SyncStatus.syncing => 'Syncing…',
      SyncStatus.offline => 'Offline',
      SyncStatus.failed => 'Failed',
    };
    return Chip(label: Text(label));
  }
}