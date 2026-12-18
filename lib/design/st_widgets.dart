import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

export '../services/bill_pdf_service.dart' show formatIndianMoney;

import '../constants.dart';
import '../services/phone_number.dart';
import '../screens/auth/login_screen.dart';
import '../state/auth_session.dart';
import '../widgets/st_logo.dart';
import 'st_tokens.dart';

enum STStatTone { neutral, warning }

enum STBadgeTone { neutral, success, warning, danger }

enum STStatus {
  healthy,
  lowStock,
  outOfStock;

  static STStatus forTotal(int total) {
    if (total <= 0) return STStatus.outOfStock;
    if (total <= kLowStockThreshold) return STStatus.lowStock;
    return STStatus.healthy;
  }
}

class STHeader extends StatelessWidget implements PreferredSizeWidget {
  const STHeader({
    super.key,
    required this.eyebrow,
    required this.title,
    this.actions = const [],
    this.showBack = false,
    this.showLogout = true,
  });

  final String eyebrow;
  final String title;
  final List<STHeaderAction> actions;
  final bool showBack;
  final bool showLogout;

  @override
  Size get preferredSize => const Size.fromHeight(88);

  @override
  Widget build(BuildContext context) {
    final statusBarHeight = MediaQuery.of(context).padding.top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Container(
        color: STTokens.background,
        padding: EdgeInsets.fromLTRB(
            STTokens.space16,
            statusBarHeight + STTokens.space8,
            STTokens.space16,
            STTokens.space12),
        child: Row(
          children: [
            if (showBack) const BackButton(color: STTokens.primary),
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: STTokens.surface,
                border: Border.all(color: STTokens.accent),
              ),
              child: const StLogo(size: 32),
            ),
            const SizedBox(width: STTokens.space8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(eyebrow.toUpperCase(),
                      style: const TextStyle(
                        color: STTokens.inkSoft,
                        fontSize: STTokens.headerEyebrowSize,
                        height: 1.1,
                        letterSpacing: STTokens.headerEyebrowLetterSpacing,
                      )),
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: STTokens.ink,
                        fontFamily: STTokens.headingFont,
                        fontSize: STTokens.headerTitleSize,
                        height: 1.1,
                        fontWeight: STTokens.boldWeight,
                      )),
                ],
              ),
            ),
            for (final action in actions) ...[
              const SizedBox(width: STTokens.space4),
              action,
            ],
            if (showLogout) ...[
              const SizedBox(width: STTokens.space4),
              STHeaderAction(
                icon: Icons.logout,
                tooltip: 'Logout',
                onPressed: () {
                  AuthSession.instance.logout();
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                    (route) => false,
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class STHeaderAction extends StatelessWidget {
  const STHeaderAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  }) : control = null;

  const STHeaderAction.control({super.key, required Widget this.control})
      : icon = null,
        tooltip = null,
        onPressed = null;

  final IconData? icon;
  final String? tooltip;
  final VoidCallback? onPressed;
  final Widget? control;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: STTokens.headerActionSize,
      child: Material(
        color: STTokens.surface,
        shape: const CircleBorder(side: BorderSide(color: STTokens.line)),
        child: IconTheme.merge(
            data: const IconThemeData(color: STTokens.primary),
            child: control ??
                IconButton(
                  onPressed: onPressed,
                  tooltip: tooltip,
                  padding: EdgeInsets.zero,
                  icon: Icon(icon, color: STTokens.primary),
                )),
      ),
    );
  }
}

class STCard extends StatelessWidget {
  const STCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(STTokens.space16),
    this.radius = STTokens.radiusLg,
    this.borderColor = STTokens.line,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(
        color: borderColor,
        width: STTokens.borderWidth,
      ),
    );
    return Material(
      color: STTokens.transparent,
      shape: shape,
      child: Ink(
        decoration: BoxDecoration(
          color: STTokens.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: borderColor,
            width: STTokens.borderWidth,
          ),
          boxShadow: STTokens.soft,
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class STSectionLabel extends StatelessWidget {
  const STSectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: const TextStyle(
        color: STTokens.inkSoft,
        fontSize: STTokens.sectionLabelSize,
        fontWeight: STTokens.mediumWeight,
        letterSpacing: STTokens.sectionLabelLetterSpacing,
      ),
    );
  }
}

class STStat extends StatelessWidget {
  const STStat({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.tone = STStatTone.neutral,
    this.compact = false,
  });

  final IconData icon;
  final String value;
  final String label;
  final STStatTone tone;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final iconBackground = tone == STStatTone.warning
        ? STTokens.warningTint
        : STTokens.primarySoft;
    final iconForeground =
        tone == STStatTone.warning ? STTokens.warning : STTokens.primary;
    return STCard(
      radius: STTokens.radiusMd,
      padding: EdgeInsets.all(compact ? STTokens.space8 : STTokens.space12),
      child: Row(
        children: [
          Container(
            width: STTokens.statIconSize,
            height: STTokens.statIconSize,
            decoration: BoxDecoration(
              color: iconBackground,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: STTokens.space16, color: iconForeground),
          ),
          const SizedBox(width: STTokens.space8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    color: STTokens.ink,
                    fontFeatures: STTokens.numberFeatures,
                    fontSize: STTokens.statValueSize,
                    fontWeight: STTokens.boldWeight,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: STTokens.inkSoft,
                    fontSize: STTokens.statLabelSize,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class STSummaryStrip extends StatelessWidget {
  const STSummaryStrip(
      {super.key,
      required this.items,
      required this.quantity,
      required this.low});

  final int items;
  final int quantity;
  final int low;

  @override
  Widget build(BuildContext context) => STCard(
        padding: const EdgeInsets.all(STTokens.space12),
        child: IntrinsicHeight(
            child: Row(children: [
          for (final (label, number) in [
            ('Items', items),
            ('Qty', quantity),
            ('Low', low)
          ]) ...[
            if (label != 'Items') const VerticalDivider(width: 1),
            Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$number',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: STTokens.boldWeight,
                      fontFeatures: STTokens.numberFeatures,
                      color: label == 'Low' ? STTokens.warning : STTokens.ink)),
              Text(label,
                  style:
                      const TextStyle(fontSize: 11.5, color: STTokens.inkSoft)),
            ])),
          ],
        ])),
      );
}

class STSelectField<T> extends StatelessWidget {
  const STSelectField(
      {super.key,
      required this.value,
      required this.items,
      required this.onChanged,
      this.hint});

  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? hint;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: STTokens.filledButtonHeight,
        child: DecoratedBox(
          decoration: BoxDecoration(
              color: STTokens.surface,
              borderRadius: BorderRadius.circular(STTokens.radiusMd),
              border: Border.all(color: STTokens.line)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: STTokens.space12),
            child: DropdownButtonHideUnderline(
                child: DropdownButton<T>(
              value: value,
              items: items,
              onChanged: onChanged,
              isExpanded: true,
              hint: hint == null ? null : Text(hint!),
              borderRadius: BorderRadius.circular(STTokens.radiusMd),
              dropdownColor: STTokens.surface,
              icon: const Icon(Icons.expand_more, color: STTokens.primary),
            )),
          ),
        ),
      );
}

class STSearchField extends StatelessWidget {
  const STSearchField({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final shape = OutlineInputBorder(
      borderRadius: BorderRadius.circular(STTokens.radiusPill),
      borderSide: const BorderSide(
        color: STTokens.line,
        width: STTokens.borderWidth,
      ),
    );
    return SizedBox(
      height: STTokens.searchFieldHeight,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: STTokens.inkSoft),
          prefixIcon: const Icon(Icons.search, color: STTokens.inkSoft),
          filled: true,
          fillColor: STTokens.surface,
          contentPadding: EdgeInsets.zero,
          border: shape,
          enabledBorder: shape,
          focusedBorder: shape.copyWith(
            borderSide: const BorderSide(
              color: STTokens.accent,
              width: STTokens.focusBorderWidth,
            ),
          ),
        ),
      ),
    );
  }
}

class STChip extends StatelessWidget {
  const STChip({
    super.key,
    required this.label,
    this.selected = false,
    this.dotColor,
    this.onTap,
  });

  final String label;
  final bool selected;
  final Color? dotColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: STTokens.chipHeight,
      child: Material(
        color: selected ? STTokens.primaryTint : STTokens.surface,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? STTokens.primary : STTokens.line),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: STTokens.space16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected)
                  const Icon(Icons.check,
                      size: STTokens.space16, color: STTokens.primary),
                if (selected && dotColor != null)
                  const SizedBox(width: STTokens.space4),
                if (dotColor != null)
                  Container(
                    width: STTokens.chipDotSize,
                    height: STTokens.chipDotSize,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                if (selected || dotColor != null)
                  const SizedBox(width: STTokens.space8),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? STTokens.primary : STTokens.ink,
                    fontWeight: selected
                        ? STTokens.mediumWeight
                        : STTokens.regularWeight,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class STBadge extends StatelessWidget {
  const STBadge({
    super.key,
    required this.label,
    this.tone = STBadgeTone.neutral,
    this.compact = false,
  });

  final String label;
  final STBadgeTone tone;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (tone) {
      STBadgeTone.neutral => (STTokens.primarySoft, STTokens.primary),
      STBadgeTone.success => (STTokens.successTint, STTokens.success),
      STBadgeTone.warning => (STTokens.warningTint, STTokens.warning),
      STBadgeTone.danger => (STTokens.dangerTint, STTokens.danger),
    };
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: STTokens.space8,
        vertical: compact ? 2 : STTokens.space4,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(STTokens.radiusPill),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: STTokens.badgeTextSize,
          height: compact ? 1.1 : null,
          fontWeight: STTokens.mediumWeight,
        ),
      ),
    );
  }
}

class STQty extends StatelessWidget {
  const STQty({
    super.key,
    required this.value,
    required this.one,
    this.many,
  });

  final int value;
  final String one;
  final String? many;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
              text: '$value ',
              style: TextStyle(
                fontSize: 19,
                fontWeight: STTokens.boldWeight,
                fontFeatures: STTokens.numberFeatures,
                color: value == 0 ? STTokens.danger : STTokens.ink,
              )),
          TextSpan(
              text: stPlural(value, one, many),
              style: const TextStyle(fontSize: 11.5, color: STTokens.inkSoft)),
        ],
      ),
      textHeightBehavior: const TextHeightBehavior(
        applyHeightToFirstAscent: false,
        applyHeightToLastDescent: false,
      ),
      style: const TextStyle(height: 1),
    );
  }
}

class STStockCard extends StatelessWidget {
  const STStockCard({
    super.key,
    required this.photo,
    required this.title,
    required this.subtitle,
    required this.sets,
    required this.boxes,
    this.description,
    this.dotColor,
    this.status,
    this.matchLabel,
    this.detail,
    this.trailingAction,
    this.expandedContent,
    this.setsLabel = 'set',
    this.setsPluralLabel = 'sets',
    this.boxesLabel = 'box',
    this.boxesPluralLabel = 'boxes',
    this.onTap,
    this.onSell,
    this.showSell = true,
  });

  final Widget photo;
  final String title;
  final String subtitle;
  final int sets;
  final int boxes;
  final String? description;
  final Color? dotColor;
  final STStatus? status;
  final String? matchLabel;
  final String? detail;
  final Widget? trailingAction;
  final Widget? expandedContent;
  final String setsLabel;
  final String setsPluralLabel;
  final String boxesLabel;
  final String boxesPluralLabel;
  final VoidCallback? onTap;
  final VoidCallback? onSell;
  final bool showSell;

  @override
  Widget build(BuildContext context) {
    final stockStatus = status ?? STStatus.forTotal(sets + boxes);
    final badge = switch (stockStatus) {
      STStatus.healthy => null,
      STStatus.lowStock => const STBadge(
          label: 'Low stock', tone: STBadgeTone.warning, compact: true),
      STStatus.outOfStock => const STBadge(
          label: 'Out of stock', tone: STBadgeTone.danger, compact: true),
    };
    final titleRow = Row(
      children: [
        if (dotColor != null) ...[
          Container(
            width: STTokens.stockDotSize,
            height: STTokens.stockDotSize,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: STTokens.space4),
        ],
        Expanded(
          child: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                height: 1.15,
                fontWeight: STTokens.mediumWeight,
              )),
        ),
      ],
    );
    final subtitleLine = Tooltip(
      message: subtitle,
      child: Text(subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              height: 1.1,
              color: STTokens.inkSoft,
              fontSize: STTokens.stockSubtitleSize)),
    );
    final counts = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(children: [
        STQty(value: sets, one: setsLabel, many: setsPluralLabel),
        const SizedBox(width: STTokens.space16),
        STQty(value: boxes, one: boxesLabel, many: boxesPluralLabel),
      ]),
    );
    final sell = SizedBox(
      width: 58,
      height: STTokens.sellButtonHeight,
      child: FilledButton(
        onPressed: stockStatus == STStatus.outOfStock ? null : onSell,
        style: FilledButton.styleFrom(
          disabledBackgroundColor: STTokens.sand,
          disabledForegroundColor: STTokens.inkFaint,
          padding: const EdgeInsets.symmetric(horizontal: STTokens.space8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Sell')),
      ),
    );
    return STCard(
      onTap: onTap,
      padding: const EdgeInsets.all(10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 210 ||
              (showSell &&
                  constraints.maxWidth < 280 &&
                  MediaQuery.textScalerOf(context).scale(16) >= 20);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (description case final text?) ...[
                Tooltip(
                  message: text,
                  triggerMode: TooltipTriggerMode.tap,
                  child: Text(text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15,
                          height: 1.15,
                          fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: STTokens.space4),
              ],
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(STTokens.radiusMd),
                    child: SizedBox.square(
                        dimension: STTokens.stockPhotoSize, child: photo),
                  ),
                  const SizedBox(width: STTokens.space8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (badge == null || narrow)
                          titleRow
                        else
                          Row(children: [
                            Expanded(child: titleRow),
                            const SizedBox(width: STTokens.space4),
                            Flexible(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: FittedBox(
                                    fit: BoxFit.scaleDown, child: badge),
                              ),
                            ),
                          ]),
                        if (!narrow && matchLabel != null)
                          Row(children: [
                            Expanded(child: subtitleLine),
                            const SizedBox(width: STTokens.space4),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Text(matchLabel!,
                                    style: const TextStyle(
                                        fontSize: STTokens.stockSubtitleSize)),
                              ),
                            ),
                          ])
                        else
                          subtitleLine,
                        if (narrow && badge != null)
                          FittedBox(fit: BoxFit.scaleDown, child: badge),
                        if (detail case final detail?)
                          Text(detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: STTokens.inkSoft,
                                  fontSize: STTokens.stockSubtitleSize)),
                        if (!narrow) counts,
                      ],
                    ),
                  ),
                  if (!narrow && trailingAction != null) trailingAction!,
                  if (!narrow && showSell) ...[
                    const SizedBox(width: STTokens.space8),
                    sell
                  ],
                ],
              ),
              if (narrow && matchLabel != null)
                Text(matchLabel!,
                    style: const TextStyle(
                        height: 1, fontSize: STTokens.stockSubtitleSize)),
              if (narrow)
                Row(children: [
                  Expanded(child: counts),
                  if (trailingAction != null) trailingAction!,
                  if (showSell) sell,
                ]),
              if (expandedContent != null) ...[
                const SizedBox(height: STTokens.space12),
                const Divider(height: 1),
                const SizedBox(height: STTokens.space8),
                expandedContent!,
              ],
            ],
          );
        },
      ),
    );
  }
}

class STNavItem {
  const STNavItem({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

class STBottomNav extends StatelessWidget {
  const STBottomNav({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    this.pager,
  });

  final List<STNavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final PageController? pager;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: STTokens.bottomNavHeight,
      decoration: const BoxDecoration(
        color: STTokens.surface,
        border: Border(
          top: BorderSide(
            color: STTokens.line,
            width: STTokens.borderWidth,
          ),
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth / items.length;
            final pillWidth = width < 54 ? width : 54.0;
            final top = ((constraints.maxHeight -
                        30 -
                        MediaQuery.textScalerOf(context)
                                .scale(STTokens.bottomNavLabelSize) *
                            1.2) /
                    2)
                .clamp(0.0, constraints.maxHeight)
                .toDouble();
            Widget pill(double page) => PositionedDirectional(
                key: const ValueKey('bottom-navigation-pill'),
                start: width * page + (width - pillWidth) / 2,
                top: top,
                width: pillWidth,
                height: 30,
                child: IgnorePointer(
                    child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: STTokens.primaryTint,
                    borderRadius: BorderRadius.circular(STTokens.radiusPill),
                  ),
                )));
            final controller = pager;
            if (controller == null || MediaQuery.disableAnimationsOf(context)) {
              return Stack(children: [pill(index.toDouble())]);
            }
            return AnimatedBuilder(
              animation: controller,
              builder: (_, __) => Stack(children: [
                pill((controller.hasClients ? controller.page : null)
                        ?.clamp(0.0, items.length - 1.0)
                        .toDouble() ??
                    index.toDouble()),
              ]),
            );
          }),
          Row(children: [
            for (var itemIndex = 0; itemIndex < items.length; itemIndex++)
              Expanded(
                child: InkWell(
                  onTap: () => onTap(itemIndex),
                  child: Column(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 54,
                              height: 30,
                              child: Icon(items[itemIndex].icon,
                                  color: itemIndex == index
                                      ? STTokens.primary
                                      : STTokens.inkSoft),
                            ),
                            Text(
                              items[itemIndex].label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: itemIndex == index
                                    ? STTokens.primary
                                    : STTokens.inkSoft,
                                fontSize: STTokens.bottomNavLabelSize,
                                fontWeight: itemIndex == index
                                    ? STTokens.boldWeight
                                    : STTokens.regularWeight,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ]),
        ],
      ),
    );
  }
}

class STDashedCard extends StatelessWidget {
  const STDashedCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(STTokens.space16),
    this.borderColor = STTokens.accent,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _DashedBorderPainter(borderColor),
      child: Material(
        color: STTokens.surface,
        borderRadius: BorderRadius.circular(STTokens.radiusLg),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final borderPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          bounds.deflate(
            STTokens.dashedBorderWidth * STTokens.strokeCenterInset,
          ),
          const Radius.circular(STTokens.radiusLg),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = STTokens.dashedBorderWidth;
    for (final metric in borderPath.computeMetrics()) {
      var distance = STTokens.zero;
      while (distance < metric.length) {
        final end = (distance + STTokens.dashLength)
            .clamp(STTokens.zero, metric.length)
            .toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + STTokens.dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color;
}

class STSegmented extends StatelessWidget {
  const STSegmented({
    super.key,
    required this.options,
    required this.index,
    required this.onChanged,
  });

  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.all(STTokens.space4),
      decoration: BoxDecoration(
        color: STTokens.tint,
        borderRadius: BorderRadius.circular(STTokens.radiusMd),
      ),
      child: Row(
        children: [
          for (var optionIndex = 0; optionIndex < options.length; optionIndex++)
            Expanded(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: STTokens.space4),
                child: Material(
                  color: optionIndex == index
                      ? STTokens.primary
                      : STTokens.transparent,
                  borderRadius: BorderRadius.circular(STTokens.radiusSm),
                  child: InkWell(
                    onTap: () => onChanged(optionIndex),
                    borderRadius: BorderRadius.circular(STTokens.radiusSm),
                    child: Center(
                      child: Text(
                        options[optionIndex],
                        style: TextStyle(
                          color: optionIndex == index
                              ? STTokens.onPrimary
                              : STTokens.inkSoft,
                          fontWeight: STTokens.mediumWeight,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class STStepper extends StatelessWidget {
  const STStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    this.labelAbove = false,
    this.valueEditor,
  });

  final String label;
  final int value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final bool labelAbove;
  final Widget? valueEditor;

  @override
  Widget build(BuildContext context) {
    final caption = Text(
      label,
      style: const TextStyle(
        color: STTokens.ink,
        fontWeight: STTokens.mediumWeight,
      ),
    );
    final valueGap = valueEditor == null ? STTokens.space8 : STTokens.space4;
    final controls = [
      _StepperButton(
          icon: Icons.remove, tooltip: 'Decrease $label', onPressed: onMinus),
      SizedBox(width: valueGap),
      if (valueEditor case final editor?)
        Flexible(child: SizedBox(width: 56, child: editor))
      else
        Text(
          '$value',
          style: const TextStyle(
            color: STTokens.ink,
            fontWeight: STTokens.boldWeight,
            fontSize: 18,
            fontFeatures: STTokens.numberFeatures,
          ),
        ),
      SizedBox(width: valueGap),
      _StepperButton(
          icon: Icons.add, tooltip: 'Increase $label', onPressed: onPlus),
    ];
    if (labelAbove) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          caption,
          const SizedBox(height: STTokens.space4),
          Row(children: controls),
        ],
      );
    }
    return Row(
      children: [Expanded(child: caption), ...controls],
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: STTokens.stepperButtonSize,
      height: STTokens.stepperButtonSize,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: STTokens.primaryTint,
          foregroundColor: STTokens.primary,
        ),
        icon: Icon(icon),
      ),
    );
  }
}

class STEmptyState extends StatelessWidget {
  const STEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: STTokens.inkFaint),
          const SizedBox(height: STTokens.space16),
          Text(
            title,
            style: const TextStyle(
              color: STTokens.ink,
              fontSize: STTokens.stockTitleSize,
              fontWeight: STTokens.boldWeight,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: STTokens.space8),
          Text(
            subtitle,
            style: const TextStyle(
                color: STTokens.inkSoft, fontSize: STTokens.stockSubtitleSize),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[
            const SizedBox(height: STTokens.space20),
            action!,
          ],
        ],
      ),
    );
  }
}

class STLoading extends StatelessWidget {
  const STLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(STTokens.space32),
        child: CircularProgressIndicator(),
      ),
    );
  }
}

class STFormField extends StatelessWidget {
  const STFormField({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.onTap,
    this.readOnly = false,
    this.phoneNumber = false,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final bool readOnly;
  final bool phoneNumber;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: STTokens.searchFieldHeight,
      child: TextField(
        controller: controller,
        readOnly: readOnly,
        keyboardType: phoneNumber ? TextInputType.number : null,
        inputFormatters: phoneNumber ? phoneNumberFormatters : null,
        onChanged: onChanged,
        onTap: onTap,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: STTokens.inkSoft),
          filled: true,
          fillColor: readOnly ? STTokens.tint : STTokens.surface,
          contentPadding: EdgeInsets.zero,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(STTokens.radiusPill),
            borderSide: const BorderSide(
                color: STTokens.line, width: STTokens.borderWidth),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(STTokens.radiusPill),
            borderSide: const BorderSide(
                color: STTokens.line, width: STTokens.borderWidth),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(STTokens.radiusPill),
            borderSide: const BorderSide(
                color: STTokens.accent, width: STTokens.focusBorderWidth),
          ),
        ),
      ),
    );
  }
}

String stPlural(int n, String one, [String? many]) {
  return n == 1 ? one : (many ?? '${one}s');
}
