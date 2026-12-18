// Replace your existing add_edit_screen.dart with this file (same folder).
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../constants.dart';
import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../state/auth_session.dart';
import '../../models/box_inventory.dart';
import '../../services/bangle_embedding_service.dart';
import '../../sync/sync_service.dart';
import '../../utils/custom_options.dart';
import '../../utils/image_store.dart';
import '../../widgets/bangle_image.dart';
import '../../widgets/box_contents_editor.dart';
import '../../widgets/color_dot.dart';

class AddEditScreen extends StatefulWidget {
  final Bangle? bangle; // null = add new
  final String addedBy;

  const AddEditScreen({super.key, this.bangle, this.addedBy = 'staff'});

  @override
  State<AddEditScreen> createState() => _AddEditScreenState();
}

class _AddEditScreenState extends State<AddEditScreen> {
  static const double _photoHeight = 208; // ~16:9 on a phone

  final _formKey = GlobalKey<FormState>();
  final _desc = TextEditingController();
  final _setsController = TextEditingController(text: '0');
  final _boxesController = TextEditingController(text: '0');
  final _customInput = TextEditingController();
  final _customFocus = FocusNode();
  final _picker = ImagePicker();

  late final ValueNotifier<String> _color;
  late final ValueNotifier<String> _type;
  late final ValueNotifier<String> _size;
  late final ValueNotifier<String> _setsText;
  late final ValueNotifier<String> _boxesText;
  late final ValueNotifier<String?> _imagePath;
  late final ValueNotifier<List<double>?> _imageEmbedding;
  late final BoxContentsController _box;
  late final BundleContentsController _bundle;

  List<String> _savedColors = [];
  List<String> _savedSizes = [];
  final List<String> _extraColors = [];
  final List<String> _extraSizes = [];
  String? _editingOption; // 'color' | 'size'
  String? _imageError;
  String? _customError;
  String _initialSignature = '';
  bool _saving = false;
  bool _saved = false;
  bool _processingPhoto = false;
  bool _popCommitted = false;
  bool _bundleMode = false;
  bool _openBundle = false;
  bool _wholeOnly = false;

  /// Old box stock that has no contents recorded yet.
  bool _configureLegacyBoxes = false;

  /// The item already has box stock (staff cannot edit counts by hand).
  BoxInventory? _inventory;

  bool get _boxManaged => _inventory != null && _inventory!.configured;

  bool get _showBoxEditor => widget.bangle == null || _configureLegacyBoxes;

  int get _setsValue => int.tryParse(_setsText.value) ?? 0;
  int get _boxesValue => int.tryParse(_boxesText.value) ?? 0;

  String get _signature =>
      '${_imagePath.value ?? ''}|${_desc.text}|${_setsText.value}|${_boxesText.value}|'
      '${_type.value}|${_color.value}|${_size.value}|${_box.signature}|'
      '$_bundleMode|$_openBundle|$_wholeOnly|${_bundle.signature}';

  bool get _dirty => !_saving && _signature != _initialSignature;

  Object get _heroTag => 'bangle-image-${widget.bangle?.id ?? 'new'}';

  List<String> get _colors => buildOptions(kColors, [
        ..._savedColors,
        ..._extraColors,
        if (_color.value.isNotEmpty) _color.value,
      ]);

  List<String> get _sizes => buildOptions(kSizes, [
        ..._savedSizes,
        ..._extraSizes,
        if (_size.value.isNotEmpty) _size.value,
      ]).where((size) => size.trim().toLowerCase() != 'bundle of 20').toList();

  @override
  void initState() {
    super.initState();
    final b = widget.bangle;
    _type = ValueNotifier<String>(b?.type ?? kBangleTypes.first);
    _color = ValueNotifier<String>(b?.color ?? kColors.first);
    _size = ValueNotifier<String>(b?.size ?? kSizes.first);
    _imagePath = ValueNotifier<String?>(b?.imagePath);
    _imageEmbedding = ValueNotifier<List<double>?>(b?.imageEmbedding);
    _desc.text = b?.description ?? '';
    _setsController.text = b?.sets.toString() ?? '0';
    _boxesController.text = b?.boxes.toString() ?? '0';
    _setsText = ValueNotifier<String>(_setsController.text);
    _boxesText = ValueNotifier<String>(_boxesController.text);
    _box = BoxContentsController(color: _color.value, size: _size.value);
    _bundle = BundleContentsController(size: _size.value);
    _initialSignature = _signature;
    _setsController.addListener(_syncSets);
    _boxesController.addListener(_syncBoxes);
    _loadOptions();
    _loadBoxState();
  }

  Future<void> _loadBoxState() async {
    final bangle = widget.bangle;
    if (bangle == null) return;
    final inventory = await DbHelper.instance.getBoxInventory(bangle.id!);
    if (!mounted || inventory == null) return;
    setState(() {
      _inventory = inventory;
      _configureLegacyBoxes = !inventory.configured;
    });
  }

  @override
  void dispose() {
    _setsController.removeListener(_syncSets);
    _boxesController.removeListener(_syncBoxes);
    _desc.dispose();
    _setsController.dispose();
    _boxesController.dispose();
    _box.dispose();
    _bundle.dispose();
    _customInput.dispose();
    _customFocus.dispose();
    _type.dispose();
    _color.dispose();
    _size.dispose();
    _setsText.dispose();
    _boxesText.dispose();
    _imagePath.dispose();
    _imageEmbedding.dispose();
    super.dispose();
  }

  void _syncSets() {
    if (_setsText.value != _setsController.text) {
      _setsText.value = _setsController.text;
    }
  }

  void _syncBoxes() {
    if (_boxesText.value != _boxesController.text) {
      _boxesText.value = _boxesController.text;
    }
  }

  void _changeCount(TextEditingController controller, int current, int delta) {
    controller.text = (current + delta).clamp(0, 99999).toString();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadOptions() async {
    final colors = await DbHelper.instance.getDistinctColors();
    final sizes = await DbHelper.instance.getDistinctSizes();
    if (!mounted) return;
    setState(() {
      _savedColors = colors;
      _savedSizes = sizes;
    });
  }

  void _startCustom(String kind) {
    if (_editingOption == kind) {
      _closeCustom();
      return;
    }
    setState(() {
      _editingOption = kind;
      _customError = null;
      _customInput.clear();
    });
    _customFocus.requestFocus();
  }

  void _closeCustom() {
    setState(() {
      _editingOption = null;
      _customError = null;
      _customInput.clear();
    });
    _customFocus.unfocus();
  }

  void _confirmCustom() {
    final kind = _editingOption;
    if (kind == null) return;
    final isColor = kind == 'color';
    final value = isColor
        ? normalizeCustomColor(_customInput.text)
        : normalizeCustomSize(_customInput.text);
    if (value.isEmpty) {
      setState(() => _customError = 'Enter a value');
      return;
    }

    final options = isColor ? _colors : _sizes;
    final existing =
        options.firstWhere((v) => sameOption(v, value), orElse: () => '');
    if (existing.isNotEmpty) {
      // Duplicate: select the existing chip instead of adding another one.
      if (isColor) {
        _color.value = existing;
      } else {
        _size.value = existing;
      }
      _closeCustom();
      return;
    }

    setState(() {
      if (isColor) {
        _extraColors.add(value);
        _color.value = value;
      } else {
        _extraSizes.add(value);
        _size.value = value;
      }
      _editingOption = null;
      _customError = null;
      _customInput.clear();
    });
    _customFocus.unfocus();
  }

  void _removeSuggestion(String kind, String value) {
    final saved = kind == 'color' ? _savedColors : _savedSizes;
    if (saved.any((v) => sameOption(v, value))) {
      _snack('In use by stock; option kept');
      return;
    }
    setState(() {
      if (kind == 'color') {
        _extraColors.removeWhere((v) => sameOption(v, value));
      } else {
        _extraSizes.removeWhere((v) => sameOption(v, value));
      }
    });
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_processingPhoto || _saving) return;
    setState(() => _processingPhoto = true);
    try {
      final x = await _picker.pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 1024,
      );
      if (x == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final saved = await File(x.path).copy(
          p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}.jpg'));
      try {
        await createThumbnail(saved.path);
        final embedding =
            await BangleEmbeddingService.instance.embedFile(saved.path);
        if (!mounted) {
          await deleteImageFiles(saved.path);
          return;
        }
        _imagePath.value = saved.path;
        _imageEmbedding.value = embedding;
        setState(() => _imageError = null);
      } catch (error) {
        await deleteImageFiles(saved.path);
        _snack('Could not analyze this bangle photo: $error');
      }
    } on PlatformException catch (error) {
      _snack('Could not open camera or gallery: ${error.message}');
    } on FileSystemException catch (error) {
      _snack('Could not save bangle photo: ${error.message}');
    } finally {
      if (mounted) setState(() => _processingPhoto = false);
    }
  }

  void _showPickerSheet() {
    showModalBottomSheet(
      context: context,
      sheetAnimationStyle: STTokens.sheetMotion(context),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.camera_alt),
              title: const Text('Take photo'),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.camera);
              },
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving || _processingPhoto) return;
    if (!_formKey.currentState!.validate()) return;

    final path = _imagePath.value;
    if (path == null) {
      setState(() => _imageError = 'Add a photo of the bangles');
      return;
    }

    final isNew = widget.bangle == null;
    final boxMode = _showBoxEditor;
    if (boxMode && _bundleMode) {
      final problem = _bundle.validate();
      if (problem != null) {
        _snack(problem);
        return;
      }
    } else if (boxMode) {
      final problem = _box.validate(needBoxes: !_configureLegacyBoxes, wholeOnly: _wholeOnly);
      if (problem != null) {
        _snack(problem);
        return;
      }
    } else if (!_boxManaged && _setsValue + _boxesValue < 1) {
      _snack('Add at least one set or box.');
      return;
    }

    final current = widget.bangle;
    if (AuthSession.instance.role == AppRole.staff &&
        current != null &&
        !_boxManaged &&
        !_configureLegacyBoxes &&
        (_setsValue < current.sets || _boxesValue < current.boxes)) {
      _snack('Ask an admin to reduce existing stock quantities.');
      return;
    }

    setState(() => _saving = true);
    try {
      final embedding = _imageEmbedding.value ??
          await BangleEmbeddingService.instance.embedFile(path);
      final newBundleItem = isNew && boxMode && _bundleMode;
      final newBoxItem = isNew && boxMode && !_bundleMode;
      final b = Bangle(
        id: widget.bangle?.id,
        imagePath: path,
        imageRemotePath: widget.bangle?.imagePath == path
            ? widget.bangle?.imageRemotePath
            : null,
        imageEmbedding: embedding,
        type: _type.value,
        description: _desc.text.trim(),
        // A mixed box shows "Multicolour" on the item card.
        color: newBoxItem ? _box.coverColor : _color.value,
        size: newBundleItem
            ? 'Bundle of 20'
            : newBoxItem
                ? _box.coverSize
                : _size.value,
        // Box quantities are changed by the explicit box correction actions.
        sets: newBundleItem
            ? (_bundle.bundles * 20 + _bundle.looseTotal)
            : newBoxItem
                ? (_wholeOnly ? _box.setsPerBox : _box.totalSets)
                : _boxManaged
                    ? _setsValue
                    : _setsValue,
        boxes: newBundleItem
            ? _bundle.bundles
            : newBoxItem
                ? (_wholeOnly ? 0 : _box.boxes)
                : _boxManaged
                    ? _boxesValue
                    : _boxesValue,
        createdAt: widget.bangle?.createdAt,
        addedBy: widget.bangle?.addedBy ?? widget.addedBy,
      );

      late final Bangle saved;
      if (newBundleItem) {
        saved = b.copyWith(
          id: await DbHelper.instance.createBoxInventory(
            cover: b,
            sealedBoxes: _bundle.bundles,
            looseVariants: _bundle.looseVariants(_color.value),
            variants: _bundle.toVariants(_color.value),
            isBundle: true,
          ),
        );
      } else if (newBoxItem) {
        saved = b.copyWith(
          id: await DbHelper.instance.createBoxInventory(
            cover: b,
            sealedBoxes: _wholeOnly ? 0 : _box.boxes,
            variants: _box.toVariants(wholeOnly: _wholeOnly),
            wholeOnly: _wholeOnly,
          ),
        );
      } else if (isNew) {
        saved = b.copyWith(id: await DbHelper.instance.insert(b));
      } else if (_configureLegacyBoxes) {
        await DbHelper.instance.setBoxRecipe(
          bangleId: widget.bangle!.id!,
          variants: _box.toVariants(),
        );
        saved = (await DbHelper.instance.getAll())
            .firstWhere((item) => item.id == widget.bangle!.id);
      } else {
        await DbHelper.instance.update(b);
        final oldPath = widget.bangle!.imagePath;
        if (oldPath != path) await deleteImageFiles(oldPath);
        saved = b;
      }

      if (!mounted) return;
      if (!MediaQuery.disableAnimationsOf(context)) {
        setState(() => _saved = true);
        await Future<void>.delayed(const Duration(milliseconds: 220));
        if (!mounted) return;
      }
      if (Supabase.instance.isInitialized &&
          Supabase.instance.client.auth.currentUser != null) {
        final messenger = ScaffoldMessenger.of(context);
        unawaited(_syncSavedStock(messenger));
      }
      _commitPop(saved);
    } catch (error) {
      if (mounted) setState(() => _saving = false);
      _snack('Could not save bangle: $error');
    }
  }

  Future<void> _syncSavedStock(ScaffoldMessengerState messenger) async {
    String? failure;
    try {
      final result = await SyncService.instance.sync(waitForCurrent: true);
      if (!result.isOk) failure = result.message;
    } catch (error) {
      failure = error.toString();
    }
    if (failure != null && messenger.mounted) {
      messenger.showSnackBar(SnackBar(
        content: Text('Saved on this phone; $failure'),
      ));
    }
  }

  void _commitPop([Bangle? result]) {
    _popCommitted = true;
    if (mounted) Navigator.pop(context, result);
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your edits to this item will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope<Bangle?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || _popCommitted) return;
        if (_dirty && await _confirmDiscard()) {
          _commitPop();
        } else if (!_dirty) {
          _commitPop();
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: STHeader(
          eyebrow: 'Staff',
          showBack: true,
          title: widget.bangle == null ? 'Add stock' : 'Edit stock',
        ),
        body: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    const STSectionLabel('Photo'),
                    const SizedBox(height: 8),
                    _PhotoField(
                      path: _imagePath,
                      heroTag: _heroTag,
                      height: _photoHeight,
                      error: _imageError,
                      processing: _processingPhoto,
                      onTap: _showPickerSheet,
                    ),
                    const SizedBox(height: 20),
                    _section(
                      context: context,
                      title: 'Item details',
                      children: [
                        Text('Bangle type', style: theme.textTheme.bodySmall),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue: _type.value,
                          isExpanded: true,
                          items: [
                            for (final type in kBangleTypes)
                              DropdownMenuItem(
                                value: type,
                                child: Text(type),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) _type.value = value;
                          },
                        ),
                        if (!_showBoxEditor && _inventory?.isBundle != true) ...[
                          const SizedBox(height: 20),
                          Text(_boxManaged ? 'Product colour' : 'Colour',
                              style: theme.textTheme.bodySmall),
                          const SizedBox(height: 8),
                          _OptionChips(
                            value: _color,
                            options: _colors,
                            presets: kColors,
                            showDots: true,
                            onCustom: () => _startCustom('color'),
                            onRemove: (v) => _removeSuggestion('color', v),
                          ),
                          if (_editingOption == 'color') _customField('color'),
                          const SizedBox(height: 20),
                          Text(_boxManaged ? 'Product size' : 'Size',
                              style: theme.textTheme.bodySmall),
                          const SizedBox(height: 8),
                          _OptionChips(
                            value: _size,
                            options: _sizes,
                            presets: kSizes,
                            onCustom: () => _startCustom('size'),
                            onRemove: (v) => _removeSuggestion('size', v),
                          ),
                          if (_editingOption == 'size') _customField('size'),
                        ],
                        const SizedBox(height: 8),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _section(
                      context: context,
                      title: 'Stock',
                      children: [
                        if (_showBoxEditor) ...[
                          if (widget.bangle == null) ...[
                            Text('Add stock as',
                                style: theme.textTheme.bodySmall),
                            const SizedBox(height: 8),
                            SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment(
                                  value: false,
                                  label: Text('Standard box'),
                                ),
                                ButtonSegment(
                                  value: true,
                                  label: Text('20-box bundle'),
                                ),
                              ],
                              selected: {_bundleMode},
                              onSelectionChanged: (selection) =>
                                  setState(() => _bundleMode = selection.first),
                            ),
                            const SizedBox(height: 16),
                          ],
                          if (_configureLegacyBoxes)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                'This item already has ${widget.bangle!.boxes} boxes. '
                                'Tell us what is inside one box.',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          if (widget.bangle == null && !_bundleMode)
                            SwitchListTile(
                              title: Text(_bundleMode ? 'Open bundle (leftover boxes)' : 'Whole box only (no sets)'),
                              value: _bundleMode ? _openBundle : _wholeOnly,
                              onChanged: (value) => setState(() {
                                if (_bundleMode) { _openBundle = value; } else { _wholeOnly = value; }
                              }),
                            ),
                          if (_bundleMode) ...[
                            Text(_openBundle ? 'Bundle colour' : 'Colour for all 20 boxes',
                                style: theme.textTheme.bodySmall),
                            const SizedBox(height: 8),
                            _OptionChips(
                              value: _color,
                              options: _colors,
                              presets: kColors,
                              showDots: true,
                              onCustom: () => _startCustom('color'),
                              onRemove: (value) =>
                                  _removeSuggestion('color', value),
                            ),
                            if (_editingOption == 'color')
                              _customField('color'),
                            const SizedBox(height: 16),
                            BundleContentsEditor(
                              controller: _bundle,
                              sizes: _sizes,
                              open: false,
                            ),
                          ] else
                            BoxContentsEditor(
                              controller: _box,
                              colors: _colors,
                              sizes: _sizes,
                              showBoxCount: !_configureLegacyBoxes,
                              wholeOnly: _wholeOnly,
                            ),
                        ] else if (_boxManaged) ...[
                          OutlinedButton.icon(
                            onPressed: () => _editLooseVariant(),
                            icon: const Icon(Icons.add),
                            label: const Text('Add colour / size'),
                          ),
                          _boxSummary(theme),
                        ]
                        else ...[
                          _QuantityField(
                            label: 'Sets',
                            controller: _setsController,
                            value: _setsText,
                            onStep: (delta) => _changeCount(
                                _setsController, _setsValue, delta),
                          ),
                          const SizedBox(height: 16),
                          _QuantityField(
                            label: 'Boxes',
                            controller: _boxesController,
                            value: _boxesText,
                            onStep: (delta) => _changeCount(
                                _boxesController, _boxesValue, delta),
                          ),
                        ],
                        const SizedBox(height: 20),
                        _NotesField(controller: _desc),
                      ],
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    12 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(_saved),
                    tween: Tween(begin: _saved ? .94 : 1.0, end: 1.0),
                    duration: _saved
                        ? const Duration(milliseconds: 220)
                        : Duration.zero,
                    curve: Curves.easeOutBack,
                    builder: (_, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: FilledButton.icon(
                      onPressed: _saving || _processingPhoto ? null : _save,
                      icon: _saved
                          ? const Icon(Icons.check)
                          : _saving || _processingPhoto
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.save_outlined),
                      label: Text(
                        _saved
                            ? 'Saved'
                            : _processingPhoto
                                ? 'Analyzing photo...'
                                : _saving
                                    ? 'Saving...'
                                    : 'Save',
                      ),
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          disabledBackgroundColor:
                              _saved ? STTokens.primary : null,
                          disabledForegroundColor:
                              _saved ? STTokens.surface : null),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _boxSummary(ThemeData theme) {
    final inv = _inventory!;
    final loose = inv.variants.fold<int>(
        0, (total, variant) => total + inv.remainingFor(variant));
    if (inv.isWholeOnly) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Whole boxes by colour and size · $loose loose boxes'),
        for (final variant in inv.variants) _variantCorrection(inv, variant),
      ]);
    }
    if (inv.isBundle) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Bundle of 20', style: theme.textTheme.titleSmall),
          Text(
            'Sealed bundles: ${inv.sealedBoxes} · Open bundles: ${inv.totalOpenBoxes} · Loose boxes: $loose',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 12),
          for (final variant in inv.variants)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${variant.color} · ${variant.size}: '
                '${variant.boxesPerBundle * inv.sealedBoxes} boxes sealed · '
                '${inv.remainingFor(variant)} loose · ${inv.availableFor(variant)} total boxes',
                style: theme.textTheme.bodySmall,
              ),
            ),
          for (final variant in inv.variants) _variantCorrection(inv, variant),
          OutlinedButton(onPressed: () => _adjustBoxStock('add_box'), child: const Text('Add one sealed bundle')),
          OutlinedButton(onPressed: inv.sealedBoxes == 0 ? null : () => _adjustBoxStock('remove_box'), child: const Text('Remove one sealed bundle')),
          for (var index = 0; index < inv.openBoxes.length; index++)
            Text(
              'Open bundle ${index + 1}: '
              '${inv.openBoxes[index].contents.map((variant) => '${variant.remainingSets ?? 0} ${variant.color} ${variant.size} boxes left').join(', ')}',
              style: theme.textTheme.bodySmall,
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sealed boxes: ${inv.sealedBoxes} · Open boxes: ${inv.totalOpenBoxes} · Loose sets: $loose',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 12),
        Text('Sets in each sealed box', style: theme.textTheme.bodySmall),
        for (final variant in inv.variants)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${variant.color} · ${variant.size}'),
                      Text(
                        'Sealed: ${variant.setsPerBox * inv.sealedBoxes} · '
                        'Open: ${inv.remainingFor(variant)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit colour / size',
                  onPressed: () => _editLooseVariant(variant),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: 'Remove one ${variant.color} ${variant.size} set',
                  onPressed: inv.availableFor(variant) == 0
                      ? null
                      : () => _adjustBoxStock(
                            'remove_set',
                            color: variant.color,
                            size: variant.size,
                          ),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                IconButton(
                  tooltip: 'Add one ${variant.color} ${variant.size} set',
                  onPressed: () => _adjustBoxStock(
                            'add_set',
                            color: variant.color,
                            size: variant.size,
                          ),
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _adjustBoxStock('add_box'),
          icon: const Icon(Icons.add_box_outlined),
          label: const Text('Add one sealed box'),
        ),
        OutlinedButton.icon(
          onPressed: inv.sealedBoxes + inv.totalOpenBoxes == 0
              ? null
              : () => _adjustBoxStock('remove_box'),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Remove one whole box'),
          style: OutlinedButton.styleFrom(foregroundColor: STTokens.danger),
        ),
        const SizedBox(height: 4),
        Text(
          'Adding loose sets never opens sealed boxes. Removing sets uses loose stock first.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _variantCorrection(BoxInventory inv, BoxVariant variant) => Row(children: [Expanded(child: Text('${variant.color} · ${variant.size}: ${inv.availableFor(variant)} boxes')), IconButton(tooltip: 'Edit colour / size', onPressed: () => _editLooseVariant(variant), icon: const Icon(Icons.edit_outlined)), IconButton(tooltip: 'Remove one box', onPressed: inv.remainingFor(variant) == 0 ? null : () => _adjustBoxStock('remove_set', color: variant.color, size: variant.size), icon: const Icon(Icons.remove_circle_outline)), IconButton(tooltip: 'Add one loose box', onPressed: () => _adjustBoxStock('add_set', color: variant.color, size: variant.size), icon: const Icon(Icons.add_circle_outline))]);

  Future<void> _editLooseVariant([BoxVariant? original]) async {
    final inventory = _inventory!;
    final unit = inventory.isBundle || inventory.isWholeOnly ? 'box' : 'set';
    final inventories = await DbHelper.instance.getBoxInventories();
    if (!mounted) return;
    final variants = inventories.values.expand((stock) => stock.variants);
    final colors = buildOptions(_colors, variants.map((variant) => variant.color));
    final sizes = buildOptions(_sizes, variants.map((variant) => variant.size))
        .where((size) => !sameOption(size, 'Bundle of 20'));
    final form = GlobalKey<FormState>();
    String? color = colors.where((value) => original != null && sameOption(value, original.color)).firstOrNull;
    String? size = sizes.where((value) => original != null && sameOption(value, original.size)).firstOrNull;
    final variant = await showDialog<(String, String)>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(original == null ? 'Add colour / size' : 'Edit colour / size'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (original != null)
              const Text('This changes the variant in existing loose stock and the saved sealed recipe. Quantities stay the same.'),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: color,
              decoration: const InputDecoration(labelText: 'Colour'),
              items: [
                for (final option in colors)
                  DropdownMenuItem(value: option, child: Text(option)),
              ],
              onChanged: (value) => color = value,
              validator: (value) => value == null ? 'Choose a colour' : null,
            ),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: size,
              decoration: const InputDecoration(labelText: 'Size'),
              items: [
                for (final option in sizes)
                  DropdownMenuItem(value: option, child: Text(option)),
              ],
              onChanged: (value) => size = value,
              validator: (value) => value == null ? 'Choose a size' : null,
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialogContext, (color!, size!));
              }
            },
            child: Text(original == null ? 'Add one loose $unit' : 'Save variant'),
          ),
        ],
      ),
    );
    if (!mounted || variant == null) return;
    if (original != null) {
      try {
        final updated = await DbHelper.instance.renameBoxVariant(
            widget.bangle!.id!, original, variant.$1, variant.$2);
        if (!mounted) return;
        setState(() => _inventory = updated);
        if (Supabase.instance.isInitialized &&
            Supabase.instance.client.auth.currentUser != null) {
          await _syncSavedStock(ScaffoldMessenger.of(context));
        }
      } catch (error) {
        if (mounted) _snack('Could not edit variant: $error');
      }
      return;
    }
    final existing = inventory.variants.where((entry) =>
        sameOption(entry.color, variant.$1) && sameOption(entry.size, variant.$2));
    await _adjustBoxStock('add_set',
        color: existing.firstOrNull?.color ?? variant.$1,
        size: existing.firstOrNull?.size ?? variant.$2);
  }

  Future<void> _adjustBoxStock(
    String action, {
    String? color,
    String? size,
  }) async {
    final isRemoval = action.startsWith('remove_');
    final inventory = _inventory!;
    final unit = inventory.isBundle || inventory.isWholeOnly ? 'box' : 'set';
    final subject = action == 'remove_box'
        ? 'one sealed container, or the first open container if no sealed stock remains'
        : 'one $color $size $unit';
    if (isRemoval) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
              action == 'remove_box'
                  ? (inventory.isBundle ? 'Remove a sealed bundle?' : 'Remove a whole box?')
                  : 'Remove one $unit?'),
          content: Text('This removes $subject from stock.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: STTokens.danger,
                foregroundColor: STTokens.surface,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    final wasDirty = _dirty;
    try {
      final inventory = await DbHelper.instance.adjustBoxStock(
        bangleId: widget.bangle!.id!,
        action: action,
        color: color,
        size: size,
      );
      final updated = await DbHelper.instance.getStockItem(widget.bangle!.id!);
      if (updated == null) {
        throw StateError('Updated stock item was not found.');
      }
      if (!mounted) return;
      setState(() {
        _inventory = inventory;
        _setsController.text = updated.sets.toString();
        _boxesController.text = updated.boxes.toString();
        if (!wasDirty) _initialSignature = _signature;
      });

      if (Supabase.instance.isInitialized &&
          Supabase.instance.client.auth.currentUser != null) {
        try {
          final result = await SyncService.instance.sync();
          if (!result.isOk && mounted) {
            _snack(
                'Stock updated on this phone; sync is pending. ${result.message}');
          }
        } catch (error) {
          _snack('Stock updated on this phone; cloud sync failed: $error');
        }
      } else {
        _snack('Stock updated on this phone. Sync when signed in.');
      }
    } catch (error) {
      _snack('Could not update box stock: $error');
    }
  }

  Widget _customField(String kind) {
    final isColor = kind == 'color';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _customInput,
              focusNode: _customFocus,
              autofocus: true,
              textInputAction: TextInputAction.done,
              maxLength: isColor ? kMaxColorLength : kMaxSizeLength,
              inputFormatters: isColor
                  ? null
                  : [
                      FilteringTextInputFormatter.allow(RegExp(r"[A-Za-z0-9']"))
                    ],
              decoration: InputDecoration(
                hintText: isColor ? 'e.g. Dusty Rose' : "e.g. 2'10",
                counterText: '',
                errorText: _customError,
              ),
              onSubmitted: (_) => _confirmCustom(),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _confirmCustom,
            style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }
}

class _PhotoField extends StatelessWidget {
  const _PhotoField({
    required this.path,
    required this.heroTag,
    required this.height,
    required this.error,
    required this.processing,
    required this.onTap,
  });

  final ValueNotifier<String?> path;
  final Object heroTag;
  final double height;
  final String? error;
  final bool processing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: 'Add or change bangle photo',
          child: Hero(
            tag: heroTag,
            child: GestureDetector(
              onTap: onTap,
              child: ValueListenableBuilder<String?>(
                valueListenable: path,
                builder: (context, value, _) => ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    height: height,
                    width: double.infinity,
                    color: theme.colorScheme.surfaceContainerHighest,
                    foregroundDecoration: processing
                        ? BoxDecoration(
                            color:
                                STTokens.photoBackdrop.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(20),
                          )
                        : null,
                    child: value == null
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_a_photo_outlined,
                                size: 52,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(height: 12),
                              Text('Add photo',
                                  style: theme.textTheme.titleMedium),
                            ],
                          )
                        : BangleImage(
                            path: value,
                            width: double.infinity,
                            height: height,
                            semanticLabel: 'Selected bangle photo',
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(
            error!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}

class _OptionChips extends StatelessWidget {
  const _OptionChips({
    required this.value,
    required this.options,
    required this.presets,
    this.showDots = false,
    this.onCustom,
    this.onRemove,
  });

  final ValueNotifier<String> value;
  final List<String> options;
  final List<String> presets;
  final bool showDots;
  final VoidCallback? onCustom;
  final ValueChanged<String>? onRemove;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: value,
      builder: (context, selected, _) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final option in options)
            _optionChip(
              context: context,
              label: option,
              selected: selected == option,
              avatar: showDots ? ColorDot(color: option, size: 10) : null,
              onSelected: () => value.value = option,
              onLongPress: onRemove != null && isCustomOption(option, presets)
                  ? () => onRemove!(option)
                  : null,
            ),
          if (onCustom != null)
            _optionChip(
              context: context,
              label: 'Other +',
              selected: false,
              avatar: const Icon(Icons.add, size: 14),
              onSelected: onCustom!,
            ),
        ],
      ),
    );
  }
}

/// Label on top, then  [-]  number  [+]  (full width, nothing gets cut off).
class _QuantityField extends StatelessWidget {
  const _QuantityField({
    required this.label,
    required this.controller,
    required this.value,
    required this.onStep,
  });

  final String label;
  final TextEditingController controller;
  final ValueNotifier<String> value;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: value,
      builder: (context, text, _) {
        final qty = int.tryParse(text) ?? 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'Decrease quantity',
                  onPressed: qty > 0 ? () => onStep(-1) : null,
                  icon: const Icon(Icons.remove),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    controller: controller,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    validator: _validateStockCount,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Increase quantity',
                  onPressed: () => onStep(1),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _NotesField extends StatelessWidget {
  const _NotesField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      maxLines: 3,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(
        hintText: 'Design, price or notes (optional)',
      ),
    );
  }
}

String? _validateStockCount(String? value) {
  final qty = int.tryParse(value?.trim() ?? '');
  if (qty == null) return 'Enter a quantity';
  if (qty < 0) return 'Quantity cannot be negative';
  if (qty > 99999) return 'Quantity is too large';
  return null;
}

Widget _optionChip({
  required BuildContext context,
  required String label,
  required bool selected,
  required VoidCallback onSelected,
  Widget? avatar,
  VoidCallback? onLongPress,
}) {
  final scheme = Theme.of(context).colorScheme;
  final baseStyle = Theme.of(context).textTheme.labelLarge ?? const TextStyle();
  Widget chip = ChoiceChip(
    avatar: avatar,
    label: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 150),
      child: Text(
        label,
        overflow: TextOverflow.ellipsis,
        style: baseStyle.copyWith(
          color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    ),
    selected: selected,
    showCheckmark: true,
    checkmarkColor: scheme.onPrimaryContainer,
    side: BorderSide(
      color: selected ? scheme.primary : scheme.outlineVariant,
      width: 1,
    ),
    backgroundColor: scheme.surfaceContainerHighest,
    selectedColor: scheme.primaryContainer,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
    // Compact visual size, but keep a 48px hit target.
    visualDensity: const VisualDensity(horizontal: -2, vertical: 0),
    materialTapTargetSize: MaterialTapTargetSize.padded,
    onSelected: (_) => onSelected(),
  );
  if (onLongPress != null) {
    chip = GestureDetector(onLongPress: onLongPress, child: chip);
  }
  return chip;
}

Widget _section({
  required BuildContext context,
  required String title,
  required List<Widget> children,
}) {
  return STCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 16),
        ...children,
      ],
    ),
  );
}
