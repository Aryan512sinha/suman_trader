// Put this file in: lib/widgets/box_contents_editor.dart
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/box_inventory.dart';
import '../utils/custom_options.dart';
import 'color_dot.dart';

/// One line inside a box, e.g. "Red, 2'6, 1 set".
class BoxSetRow {
  BoxSetRow({required this.color, required this.size, this.sets = 1});
  String color;
  String size;
  int sets;
}

class BoxContentsController extends ChangeNotifier {
  BoxContentsController({required String color, required String size})
      : rows = [BoxSetRow(color: color, size: size)];

  final List<BoxSetRow> rows;
  int boxes = 1;

  int get setsPerBox => rows.fold<int>(0, (t, r) => t + r.sets);
  int get totalSets => setsPerBox * boxes;

  /// Colour shown on the item card: the colour itself if every set shares it.
  String get coverColor {
    final first = rows.first.color;
    final same =
        rows.every((r) => r.color.toLowerCase() == first.toLowerCase());
    return same ? first : 'Multicolour';
  }

  String get coverSize => rows.first.size;

  String get signature =>
      '$boxes|${rows.map((r) => '${r.color}/${r.size}/${r.sets}').join(',')}';

  List<BoxVariant> toVariants({bool wholeOnly = false}) => [
        for (final r in rows)
          BoxVariant(
              color: r.color.trim(), size: r.size.trim(), setsPerBox: wholeOnly ? 0 : r.sets, boxesPerBundle: wholeOnly ? r.sets : 0),
      ];

  String? validate({bool needBoxes = true, bool wholeOnly = false}) {
    if (rows.any((r) => r.color.trim().isEmpty || r.size.trim().isEmpty)) {
      return 'Choose a colour and size for every line in the box.';
    }
    if (rows.any((r) => r.sets < 1)) {
      return 'Every line needs at least 1 set.';
    }
    if (!wholeOnly && needBoxes && boxes < 1) return 'Enter how many boxes you have.';
    return null;
  }

  /// The new line copies the one above, so staff only change what differs.
  void addRow() {
    final last = rows.last;
    rows.add(BoxSetRow(color: last.color, size: last.size));
    notifyListeners();
  }

  void removeRow(int index) {
    if (rows.length > 1) {
      rows.removeAt(index);
      notifyListeners();
    }
  }

  void change(VoidCallback fn) {
    fn();
    notifyListeners();
  }
}

class BoxContentsEditor extends StatelessWidget {
  const BoxContentsEditor({
    super.key,
    required this.controller,
    required this.colors,
    required this.sizes,
    this.showBoxCount = true,
    this.wholeOnly = false,
  });

  final BoxContentsController controller;
  final List<String> colors;
  final List<String> sizes;
  final bool showBoxCount;
  final bool wholeOnly;

  static const _other = '__other__';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(wholeOnly ? 'Whole boxes by colour and size' : 'What is inside ONE box?', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              wholeOnly ? 'Enter the number of individual whole boxes for each colour and size.' : "Add one line for each different colour or size in the box. "
              "Example: a box with 4 sizes of red = 4 lines, 1 set each.",
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < controller.rows.length; i++)
              _rowCard(context, i),
            OutlinedButton.icon(
              onPressed: controller.addRow,
              icon: const Icon(Icons.add),
              label: const Text('Add another colour / size'),
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
            ),
            const SizedBox(height: 12),
            if (wholeOnly) Text('Total: ${controller.setsPerBox} whole boxes'),
            if (!wholeOnly) Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Each box has ${controller.setsPerBox} sets',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(color: scheme.onPrimaryContainer)),
                  const SizedBox(height: 4),
                  Text(
                    controller.rows
                        .map((r) => '${r.sets} × ${r.color} ${r.size}')
                        .join('   •   '),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onPrimaryContainer),
                  ),
                ],
              ),
            ),
            if (showBoxCount && !wholeOnly) ...[
              const SizedBox(height: 16),
              _CountField(
                label: 'How many boxes like this?',
                value: controller.boxes,
                min: 1,
                onChanged: (v) => controller.change(() => controller.boxes = v),
              ),
              const SizedBox(height: 8),
              if (!wholeOnly) Text(
                '${controller.boxes} boxes × ${controller.setsPerBox} sets '
                '= ${controller.totalSets} sets in stock',
                style: theme.textTheme.bodySmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _rowCard(BuildContext context, int i) {
    final theme = Theme.of(context);
    final row = controller.rows[i];
    return Container(
      key: ObjectKey(row),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Line ${i + 1}', style: theme.textTheme.titleSmall),
              const Spacer(),
              if (controller.rows.length > 1)
                IconButton(
                  tooltip: 'Remove this line',
                  onPressed: () => controller.removeRow(i),
                  icon: const Icon(Icons.close, size: 20),
                ),
            ],
          ),
          Row(
            children: [
              Expanded(child: _dropdown(context, 'Colour', row, true, i)),
              const SizedBox(width: 8),
              Expanded(child: _dropdown(context, 'Size', row, false, i)),
            ],
          ),
          const SizedBox(height: 12),
          _CountField(
            label: wholeOnly ? 'Number of whole boxes' : 'Sets of this in one box',
            value: row.sets,
            min: 1,
            onChanged: (v) => controller.change(() => row.sets = v),
          ),
        ],
      ),
    );
  }

  Widget _dropdown(
      BuildContext context, String label, BoxSetRow row, bool isColor, int i) {
    final current = isColor ? row.color : row.size;
    final base = isColor ? colors : sizes;
    final options = [...base];
    if (current.isNotEmpty && !options.any((o) => sameOption(o, current))) {
      options.add(current);
    }
    return DropdownButtonFormField<String>(
      key: ValueKey('${isColor ? 'c' : 's'}$i-$current'),
      initialValue: current,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final o in options)
          DropdownMenuItem(
            value: o,
            child: isColor
                ? Row(children: [
                    ColorDot(color: o, size: 10),
                    const SizedBox(width: 8),
                    Flexible(child: Text(o, overflow: TextOverflow.ellipsis)),
                  ])
                : Text(o, overflow: TextOverflow.ellipsis),
          ),
        const DropdownMenuItem(value: _other, child: Text('Other…')),
      ],
      onChanged: (value) async {
        if (value == null) return;
        if (value == _other) {
          final custom = await _askValue(context, isColor: isColor);
          if (custom == null) return;
          controller
              .change(() => isColor ? row.color = custom : row.size = custom);
          return;
        }
        controller.change(() => isColor ? row.color = value : row.size = value);
      },
    );
  }

  Future<String?> _askValue(BuildContext context, {required bool isColor}) {
    final input = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isColor ? 'New colour' : 'New size'),
        content: TextField(
          controller: input,
          autofocus: true,
          maxLength: isColor ? kMaxColorLength : kMaxSizeLength,
          inputFormatters: isColor
              ? null
              : [FilteringTextInputFormatter.allow(RegExp(r"[A-Za-z0-9']"))],
          decoration: InputDecoration(
            hintText: isColor ? 'e.g. Dusty Rose' : "e.g. 2'10",
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final v = isColor
                  ? normalizeCustomColor(input.text)
                  : normalizeCustomSize(input.text);
              Navigator.pop(ctx, v.isEmpty ? null : v);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }
}

class BundleSizeRow {
  BundleSizeRow({required this.size, required this.boxes});

  String size;
  int boxes;
  int looseBoxes = 0;
}

class BundleContentsController extends ChangeNotifier {
  BundleContentsController({required String size})
      : rows = [BundleSizeRow(size: size, boxes: 20)];

  final List<BundleSizeRow> rows;
  int bundles = 1;
  int get looseTotal => rows.fold<int>(0, (sum, row) => sum + row.looseBoxes);
  List<BoxVariant> looseVariants(String color) => [for (final row in rows) if (row.looseBoxes > 0) BoxVariant(color: color.trim(), size: row.size.trim(), setsPerBox: 0, boxesPerBundle: row.looseBoxes)];

  int get boxesPerBundle =>
      rows.fold<int>(0, (total, row) => total + row.boxes);

  String get signature =>
      '$bundles|${rows.map((row) => '${row.size}/${row.boxes}/${row.looseBoxes}').join(',')}';

  List<BoxVariant> toVariants(String color) => [
        for (final row in rows)
          BoxVariant(
            color: color.trim(),
            size: row.size.trim(),
            setsPerBox: 0,
            boxesPerBundle: row.boxes,
          ),
      ];

  String? validate({bool open = false}) {
    if (rows.any((row) => row.size.trim().isEmpty || row.boxes < 1)) {
      return 'Choose a size and positive box count for every line.';
    }
    if (rows.map((row) => row.size.trim().toLowerCase()).toSet().length !=
        rows.length) {
      return 'Each size can only appear once in the bundle.';
    }
    if (open && boxesPerBundle >= 20) return 'An open bundle must contain 1 to 19 boxes.';
    if (!open && boxesPerBundle != 20) {
      return 'A bundle must contain exactly 20 boxes; currently it has $boxesPerBundle.';
    }
    if (bundles < 0 || (bundles == 0 && looseTotal == 0)) return 'Enter sealed bundles or leftover boxes.';
    if (looseTotal >= 20) return 'Enter fewer than 20 leftover boxes.';
    return null;
  }

  void addRow() {
    final donor = rows.where((row) => row.boxes > 1).firstOrNull;
    if (donor != null) donor.boxes--;
    rows.add(BundleSizeRow(size: rows.last.size, boxes: 1));
    notifyListeners();
  }

  void removeRow(int index) {
    if (rows.length == 1) return;
    final removed = rows.removeAt(index);
    rows.first.boxes += removed.boxes;
    notifyListeners();
  }

  void change(VoidCallback fn) {
    fn();
    notifyListeners();
  }
}

class BundleContentsEditor extends StatelessWidget {
  const BundleContentsEditor({
    super.key,
    required this.controller,
    required this.sizes,
    this.open = false,
  });

  final bool open;
  final BundleContentsController controller;
  final List<String> sizes;

  static const _other = '__other__';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(open ? 'Remaining boxes in open bundle' : 'Size mix in each 20-box bundle',
              style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            open ? 'Enter the remaining individual boxes by size.' : 'Choose how the 20 boxes are divided between sizes. '
            'Each bundle you add uses this same mix.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < controller.rows.length; i++) _sizeRow(context, i),
          OutlinedButton.icon(
            onPressed: controller.addRow,
            icon: const Icon(Icons.add),
            label: const Text('Add another size'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
          ),
          const SizedBox(height: 12),
          Text(
            open ? '${controller.boxesPerBundle} remaining boxes' : '${controller.boxesPerBundle} / 20 boxes per bundle',
            style: theme.textTheme.titleSmall?.copyWith(
              color: (open ? controller.boxesPerBundle < 20 : controller.boxesPerBundle == 20)
                  ? theme.colorScheme.primary
                  : theme.colorScheme.error,
            ),
          ),
          const SizedBox(height: 12),
          if (!open) _CountField(
            label: 'How many bundles did you receive?',
            value: controller.bundles,
            min: 0,
            onChanged: (value) =>
                controller.change(() => controller.bundles = value),
          ),
          const SizedBox(height: 8),
          if (!open) Text(
            '${controller.bundles} bundles × 20 boxes = '
            '${controller.bundles * 20} individual boxes + ${controller.looseTotal} leftover boxes',
            style: theme.textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _sizeRow(BuildContext context, int index) {
    final row = controller.rows[index];
    final options = [...sizes];
    if (row.size.isNotEmpty &&
        !options.any((option) => sameOption(option, row.size))) {
      options.add(row.size);
    }
    return Container(
      key: ObjectKey(row),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text('Size ${index + 1}',
                  style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              if (controller.rows.length > 1)
                IconButton(
                  tooltip: 'Remove this size',
                  onPressed: () => controller.removeRow(index),
                  icon: const Icon(Icons.close, size: 20),
                ),
            ],
          ),
          DropdownButtonFormField<String>(
            key: ValueKey('bundle-size-$index-${row.size}'),
            initialValue: row.size,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Size'),
            items: [
              for (final option in options)
                DropdownMenuItem(value: option, child: Text(option)),
              const DropdownMenuItem(value: _other, child: Text('Other…')),
            ],
            onChanged: (value) async {
              if (value == null) return;
              if (value == _other) {
                final custom = await _askSize(context);
                if (custom == null) return;
                controller.change(() => row.size = custom);
              } else {
                controller.change(() => row.size = value);
              }
            },
          ),
          const SizedBox(height: 12),
          _CountField(
            label: 'Boxes of this size in each bundle',
            value: row.boxes,
            min: 1,
            onChanged: (value) => controller.change(() => row.boxes = value),
          ),
          const SizedBox(height: 8),
          _CountField(label: 'Additional loose boxes of this size (optional)', value: row.looseBoxes, min: 0, onChanged: (value) => controller.change(() => row.looseBoxes = value)),
        ],
      ),
    );
  }

  Future<String?> _askSize(BuildContext context) {
    final input = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New size'),
        content: TextField(
          controller: input,
          autofocus: true,
          maxLength: kMaxSizeLength,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r"[A-Za-z0-9']"))
          ],
          decoration:
              const InputDecoration(hintText: "e.g. 2'10", counterText: ''),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final value = normalizeCustomSize(input.text);
              Navigator.pop(ctx, value.isEmpty ? null : value);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }
}

/// Label on top, then  [-]  number  [+]. Staff can also type the number.
class _CountField extends StatefulWidget {
  const _CountField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
  });

  final String label;
  final int value;
  final int min;
  static const _max = 99999;
  final ValueChanged<int> onChanged;

  @override
  State<_CountField> createState() => _CountFieldState();
}

class _CountFieldState extends State<_CountField> {
  late final TextEditingController _c =
      TextEditingController(text: '${widget.value}');
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _c.text = '${widget.value}'; // tidy up empty text
    });
  }

  @override
  void didUpdateWidget(covariant _CountField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && widget.value != int.tryParse(_c.text)) {
      _c.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _set(int v) {
    final n = v.clamp(widget.min, _CountField._max);
    _c.text = '$n';
    widget.onChanged(n);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton.filledTonal(
              tooltip: 'Decrease',
              onPressed: widget.value > widget.min
                  ? () => _set(widget.value - 1)
                  : null,
              icon: const Icon(Icons.remove),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _c,
                focusNode: _focus,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (t) {
                  final n = int.tryParse(t);
                  if (n != null) {
                    widget.onChanged(n.clamp(widget.min, _CountField._max));
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Increase',
              onPressed: () => _set(widget.value + 1),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ],
    );
  }
}
