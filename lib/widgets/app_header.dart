import '../design/st_tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'sync_status_chip.dart';

class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  const AppHeader(
      {super.key, required this.title, this.roleLabel = 'Admin', this.actions});

  final String title;
  final String roleLabel;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(72);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      color: STTokens.primary,
      padding: EdgeInsets.only(top: top),
      child: SizedBox(
        height: 72,
        child: Row(
          children: [
            const SizedBox(width: 16),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(roleLabel,
                    style: const TextStyle(
                        color: STTokens.accentOnDark,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                const Text('', style: TextStyle(fontSize: 0)),
              ],
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                    color: STTokens.onPrimary,
                    fontFamily: 'Playfair Display',
                    fontSize: 22,
                    fontWeight: FontWeight.w700),
              ),
            ),
            const SyncStatusChip(),
            ...?actions,
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}
