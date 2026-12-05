import 'package:flutter/material.dart';
import 'package:material_ui/material_ui.dart';

import 'sync_status_chip.dart';
import '../../theme/app_colors.dart';

class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  const AppHeader({super.key, required this.title, this.roleLabel = 'Admin', this.actions});

  final String title;
  final String roleLabel;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(72);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      color: const Color(0xFF0F4D3A),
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
                    style: TextStyle(
                        color: Color(0xFFD4AF37),
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                Text('',
                    style: TextStyle(fontSize: 0)),
              ],
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                    color: const Color(0xFFFFFFFF),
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