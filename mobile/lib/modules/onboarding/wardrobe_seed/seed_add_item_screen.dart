import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/providers/analytics_provider.dart';
import '../../../shared/services/analytics/analytics_events.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../wardrobe/image_pick.dart';
import '../widgets/blueprint_choice_card.dart';
import '../widgets/blueprint_scaffold.dart';
import 'seed_flow.dart';
import 'seed_progress.dart';
import 'seed_ui.dart';

/// "Add An Item" (Stitch `add_an_item`): the by-hand form for Build My
/// Wardrobe — photo, name*, category*, colour, price, notes. Pops with the
/// created `WardrobeItem`. [initialPhoto] prefills the photo (a batch photo
/// the scanner couldn't read).
class SeedAddItemScreen extends ConsumerStatefulWidget {
  static const path = 'manual-entry';
  static const name = 'onboarding_wardrobe_manual_entry';

  const SeedAddItemScreen({super.key, this.initialPhoto});

  final PickedImage? initialPhoto;

  @override
  ConsumerState<SeedAddItemScreen> createState() => _SeedAddItemScreenState();
}

class _SeedAddItemScreenState extends ConsumerState<SeedAddItemScreen> {
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _notes = TextEditingController();

  late PickedImage? _photo = widget.initialPhoto;
  String? _category;
  String? _colour;
  bool _showErrors = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    ref.read(analyticsProvider).capture(AnalyticsEvents.manualEntryOpened, {
      'source': 'onboarding',
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool get _nameMissing => _name.text.trim().isEmpty;
  bool get _categoryMissing => _category == null;

  Future<void> _pickPhoto() async {
    final picked = await pickWardrobeImage(context);
    if (picked != null && mounted) setState(() => _photo = picked);
  }

  Future<void> _save() async {
    if (_nameMissing || _categoryMissing) {
      setState(() => _showErrors = true);
      return;
    }
    setState(() => _saving = true);
    final price = double.tryParse(_price.text.trim().replaceAll(',', ''));
    final notes = _notes.text.trim();
    try {
      final item = await seedCreateItem(
        ref,
        name: _name.text.trim(),
        category: _category!,
        color: _colour,
        image: _photo,
        price: price,
        notes: notes.isEmpty ? null : notes,
        addedVia: 'manual',
      );
      ref.read(analyticsProvider).capture(
        AnalyticsEvents.manualEntrySubmitted,
        {'source': 'onboarding', 'category': item.category},
      );
      SeedFlow.refreshCounts(ref);
      if (!mounted) return;
      showDrapeToast(context, 'Item added to wardrobe!');
      context.pop(item);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.statusCode == 429
                ? 'Your free plan holds 30 items. Remove one to add another.'
                : e.message,
          ),
        ),
      );
    }
  }

  InputDecoration _field({String? hint, String? prefix, bool error = false}) =>
      seedInput(context, hint: hint, prefix: prefix, error: error);

  Widget _label(String label, {bool required = false, Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Text(label, style: seedLabel(context)),
          if (required)
            Text(' *', style: seedLabel(context, color: context.colors.error)),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }

  Widget _error(String message) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      children: [
        Icon(
          Icons.warning_amber_rounded,
          size: 16,
          color: context.colors.error,
        ),
        const SizedBox(width: 6),
        Text(
          message,
          style: SeedText.detail(context).copyWith(color: context.colors.error),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final nameError = _showErrors && _nameMissing;
    final categoryError = _showErrors && _categoryMissing;
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            SeedTitledHeader(
              title: 'Add An Item',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'A photo helps your stylist, but only the name and '
                      'category are needed.',
                      style: SeedText.subtitle(context),
                    ),
                    const SizedBox(height: 20),
                    if (nameError || categoryError) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: context.colors.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.error_outline,
                              color: context.colors.onErrorContainer,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Please add an item name and select a category.',
                                style: SeedText.body(
                                  context,
                                ).copyWith(color: context.colors.onErrorContainer),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _PhotoTile(
                      photo: _photo,
                      onPick: _pickPhoto,
                      onClear: () => setState(() => _photo = null),
                    ),
                    const SizedBox(height: 24),
                    _label('NAME', required: true),
                    TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      style: BlueprintText.option(context),
                      onChanged: (_) {
                        if (_showErrors) setState(() {});
                      },
                      decoration: _field(
                        hint: 'e.g. White Oxford Shirt or Silk Midi Dress',
                        error: nameError,
                      ),
                    ),
                    if (nameError) _error('Name is required'),
                    const SizedBox(height: 24),
                    _label('CATEGORY', required: true),
                    SeedCategoryChips(
                      selected: _category,
                      onSelect: (c) => setState(() => _category = c),
                    ),
                    if (categoryError) _error('Select a category'),
                    const SizedBox(height: 24),
                    _label(
                      'COLOUR',
                      trailing: _colour == null
                          ? null
                          : Text(
                              seedColourFor(_colour!).label,
                              style: SeedText.caption(
                                context,
                              ).copyWith(color: context.colors.ink),
                            ),
                    ),
                    // Two rows of six.
                    GridView.count(
                      crossAxisCount: 6,
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        for (final c in seedPalette)
                          SeedSwatch(
                            colour: c,
                            size: 36,
                            selected: c.name == _colour,
                            onTap: () => setState(
                              () => _colour = _colour == c.name ? null : c.name,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _label('PRICE IN CAD (OPTIONAL)'),
                    TextField(
                      controller: _price,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      style: BlueprintText.option(context),
                      decoration: _field(hint: '0.00', prefix: 'CAD  '),
                    ),
                    const SizedBox(height: 24),
                    _label('NOTES (OPTIONAL)'),
                    TextField(
                      controller: _notes,
                      minLines: 3,
                      maxLines: 6,
                      textCapitalization: TextCapitalization.sentences,
                      style: BlueprintText.option(context),
                      decoration: _field(
                        hint: 'Fit notes, fabric composition, care details...',
                      ),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: seedCard(context, color: context.colors.ivoryDim),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: context.colors.sageDim,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              Icons.auto_awesome,
                              size: 18,
                              color: context.colors.sage,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Stylist's tip",
                                  style: SeedText.option(context),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Accurate fabric notes help your stylist suggest '
                                  'season-appropriate combinations and laundering '
                                  'recommendations.',
                                  style: SeedText.detail(context),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SeedBottomBar(
              button: SeedPrimaryButton(
                label: 'Save item',
                leadingIcon: Icons.add,
                busy: _saving,
                onPressed: _save,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The dashed "Add a photo" well, or the picked photo with a remove button.
class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.photo,
    required this.onPick,
    required this.onClear,
  });

  final PickedImage? photo;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    if (photo != null) {
      return Stack(
        children: [
          GestureDetector(
            onTap: onPick,
            child: Container(
              height: 220,
              width: double.infinity,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: seedShadow,
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.memory(photo!.bytes, fit: BoxFit.cover),
            ),
          ),
          Positioned(
            top: 10,
            right: 10,
            child: Material(
              color: context.colors.white,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: 'Remove photo',
                icon: Icon(Icons.close, color: context.colors.ink, size: 20),
                onPressed: onClear,
              ),
            ),
          ),
        ],
      );
    }
    return Semantics(
      button: true,
      label: 'Add a photo',
      child: GestureDetector(
        onTap: onPick,
        child: Container(
          height: 200,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: BlueprintChoiceCard.radioFill(context),
            borderRadius: BorderRadius.circular(12),
          ),
          child: CustomPaint(
            painter: _DashedRRect(context.colors.taupeSoft),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: context.colors.white,
                      shape: BoxShape.circle,
                      boxShadow: seedShadow,
                    ),
                    child: Icon(
                      Icons.photo_camera_outlined,
                      color: context.colors.espressoDark,
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text('Add a photo', style: SeedText.option(context)),
                  const SizedBox(height: 2),
                  Text(
                    'Tap to upload or capture garment',
                    style: SeedText.detail(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedRRect extends CustomPainter {
  const _DashedRRect(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
      );
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
        d += 11;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRect oldDelegate) => oldDelegate.color != color;
}
