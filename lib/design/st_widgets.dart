import 'package:material_ui/material_ui.dart';

import '../constants.dart';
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

class STHeader extends StatelessWidget {
  const STHeader({
    super.key,
    required this.eyebrow,
    required this.title,
    this.actions = const [],
  });

  final String eyebrow;
  final String title;
  final List<STHeaderAction> actions;

  @override
  Widget build(BuildContext context) {
    final statusBarHeight = MediaQuery.of(context).padding.top;
    return Container(
      padding: EdgeInsets.fromLTRB(
        STTokens.space24,
        statusBarHeight + STTokens.space12,
        STTokens.space24,
        STTokens.space20,
      ),
      decoration: const BoxDecoration(
        gradient: STTokens.headerGradient,
        borderRadius: BorderRadius.vertical(
          bottom: Radius.circular(STTokens.radiusXl),
        ),
        boxShadow: STTokens.soft,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eyebrow.toUpperCase(),
                  style: const TextStyle(
                    color: STTokens.accentOnDark,
                    fontSize: STTokens.headerEyebrowSize,
                    fontWeight: STTokens.mediumWeight,
                    letterSpacing: STTokens.headerEyebrowLetterSpacing,
                  ),
                ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: STTokens.surface,
                    fontFamily: STTokens.headingFont,
                    fontSize: STTokens.headerTitleSize,
                    fontWeight: STTokens.boldWeight,
                  ),
                ),
              ],
            ),
          ),
          for (final action in actions) ...[
            const SizedBox(width: STTokens.space8),
            action,
          ],
        ],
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
        color: STTokens.actionSurface,
        shape: const CircleBorder(),
        child: control ??
            IconButton(
              onPressed: onPressed,
              tooltip: tooltip,
              padding: EdgeInsets.zero,
              icon: Icon(icon, color: STTokens.surface),
            ),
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
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: const BorderSide(
        color: STTokens.line,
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
            color: STTokens.line,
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
        color: STTokens.accentText,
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
                    fontFamily: STTokens.headingFont,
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
                      size: STTokens.space16, color: STTokens.primary)
                else if (dotColor != null)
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
    final isEmpty = value == 0;
    final quantityText = stPlural(value, one, many);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: STTokens.space4,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: isEmpty ? STTokens.dangerTint : STTokens.primarySoft,
        borderRadius: BorderRadius.circular(STTokens.radiusQty),
      ),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            color: isEmpty ? STTokens.danger : STTokens.ink,
            fontFamily: STTokens.bodyFont,
            fontSize: STTokens.badgeTextSize,
          ),
          children: [
            TextSpan(
              text: '$value ',
              style: const TextStyle(fontWeight: STTokens.boldWeight),
            ),
            TextSpan(
              text: quantityText,
              style: TextStyle(
                color: isEmpty ? STTokens.danger : STTokens.inkSoft,
                fontWeight: STTokens.regularWeight,
              ),
            ),
          ],
        ),
      ),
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
    this.dotColor,
    this.status,
    this.matchLabel,
    this.onTap,
    this.onSell,
  });

  final Widget photo;
  final String title;
  final String subtitle;
  final int sets;
  final int boxes;
  final Color? dotColor;
  final STStatus? status;
  final String? matchLabel;
  final VoidCallback? onTap;
  final VoidCallback? onSell;

  @override
  Widget build(BuildContext context) {
    final stockStatus = status ?? STStatus.forTotal(sets + boxes);
    final badge = switch (stockStatus) {
      STStatus.healthy => const STBadge(
          label: 'In stock', tone: STBadgeTone.success, compact: true),
      STStatus.lowStock =>
        const STBadge(label: 'Low', tone: STBadgeTone.warning, compact: true),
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
    final stockLine = Row(
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                STQty(value: sets, one: 'set', many: 'sets'),
                const SizedBox(width: STTokens.space4),
                STQty(value: boxes, one: 'box', many: 'boxes'),
              ],
            ),
          ),
        ),
        const SizedBox(width: STTokens.space4),
        SizedBox(
          width: 56,
          height: STTokens.sellButtonHeight,
          child: FilledButton.tonal(
            onPressed: stockStatus == STStatus.outOfStock ? null : onSell,
            style: FilledButton.styleFrom(
              disabledBackgroundColor: STTokens.sand,
              disabledForegroundColor: STTokens.inkFaint,
              minimumSize: const Size(48, STTokens.sellButtonHeight),
              padding: const EdgeInsets.symmetric(horizontal: STTokens.space8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(STTokens.radiusSm),
              ),
            ),
            child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Sell')),
          ),
        ),
      ],
    );
    return STCard(
      onTap: onTap,
      padding: const EdgeInsets.all(STTokens.space8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 210;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(STTokens.radiusSm),
                    child: SizedBox.square(
                        dimension: STTokens.stockPhotoSize, child: photo),
                  ),
                  const SizedBox(width: STTokens.space8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (narrow)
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
                            Text(matchLabel!,
                                style: const TextStyle(
                                    fontSize: STTokens.stockSubtitleSize)),
                          ])
                        else
                          subtitleLine,
                        if (narrow)
                          FittedBox(fit: BoxFit.scaleDown, child: badge)
                        else
                          stockLine,
                      ],
                    ),
                  ),
                ],
              ),
              if (narrow && matchLabel != null)
                Text(matchLabel!,
                    style: const TextStyle(
                        height: 1, fontSize: STTokens.stockSubtitleSize)),
              if (narrow) stockLine,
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
  });

  final List<STNavItem> items;
  final int index;
  final ValueChanged<int> onTap;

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
      child: Row(
        children: [
          for (var itemIndex = 0; itemIndex < items.length; itemIndex++)
            Expanded(
              child: InkWell(
                onTap: () => onTap(itemIndex),
                child: Column(
                  children: [
                    Container(
                      height: STTokens.navIndicatorHeight,
                      width: double.infinity,
                      alignment: Alignment.center,
                      child: itemIndex == index
                          ? const FractionallySizedBox(
                              widthFactor: STTokens.navIndicatorWidthFraction,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: STTokens.accent,
                                  borderRadius: BorderRadius.vertical(
                                    bottom: Radius.circular(STTokens.radiusSm),
                                  ),
                                ),
                              ),
                            )
                          : null,
                    ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            items[itemIndex].icon,
                            color: itemIndex == index
                                ? STTokens.primary
                                : STTokens.inkSoft,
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
      height: STTokens.bottomNavHeight - STTokens.space24,
      padding: const EdgeInsets.all(STTokens.space4),
      decoration: BoxDecoration(
        color: STTokens.sand,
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
                              ? STTokens.surface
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
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: STTokens.searchFieldHeight,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: STTokens.inkSoft),
          filled: true,
          fillColor: STTokens.surface,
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
