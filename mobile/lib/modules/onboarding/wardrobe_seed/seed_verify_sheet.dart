import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../shared/theme/app_colors.dart';
import '../widgets/blueprint_scaffold.dart';
import 'seed_progress.dart';
import 'seed_ui.dart';

/// What the user decided on the verify sheet. Dismissing it returns null.
sealed class SeedVerifyResult {
  const SeedVerifyResult();
}

class SeedVerifyConfirmed extends SeedVerifyResult {
  const SeedVerifyConfirmed({
    required this.name,
    required this.category,
    required this.color,
  });

  final String name;
  final String category;

  /// Lower-case colour name (`color_name`).
  final String color;
}

class SeedVerifyRemoved extends SeedVerifyResult {
  const SeedVerifyRemoved();
}

/// "We think this is Outerwear. Right?" (Stitch `verify_item_adding_your_clothes`):
/// confirm or fix the AI's name, category and colour. With [duplicateOf] set
/// it asks about a likely duplicate instead, and confirming means keep both.
Future<SeedVerifyResult?> showSeedVerifySheet(
  BuildContext context, {
  required Uint8List? imageBytes,
  required String name,
  required String category,
  required String color,
  int? confidence,
  String? duplicateOf,
}) => showSeedSheet<SeedVerifyResult>(
  context,
  (_) => _SeedVerifySheet(
    imageBytes: imageBytes,
    name: name,
    category: category,
    color: color,
    confidence: confidence,
    duplicateOf: duplicateOf,
  ),
);

class _SeedVerifySheet extends StatefulWidget {
  const _SeedVerifySheet({
    required this.imageBytes,
    required this.name,
    required this.category,
    required this.color,
    required this.confidence,
    required this.duplicateOf,
  });

  final Uint8List? imageBytes;
  final String name;
  final String category;
  final String color;
  final int? confidence;
  final String? duplicateOf;

  @override
  State<_SeedVerifySheet> createState() => _SeedVerifySheetState();
}

class _SeedVerifySheetState extends State<_SeedVerifySheet> {
  late final _name = TextEditingController(text: widget.name);
  late String _category = widget.category;
  late String _color = widget.color.trim().toLowerCase();
  late final List<SeedColour> _swatches = seedVerifySwatches(widget.color);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _confirm() {
    final name = _name.text.trim();
    Navigator.of(context).pop(
      SeedVerifyConfirmed(
        name: name.isEmpty ? widget.name : name,
        category: _category,
        color: _color,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final duplicate = widget.duplicateOf;
    final headline = duplicate != null
        ? 'This looks like your $duplicate. Keep both?'
        : 'We think this is ${seedCategoryLabel(_category)}. Right?';
    final sub = duplicate != null
        ? 'Keep both, or remove this photo to keep your closet tidy.'
        : 'Confirm or adjust before adding to your wardrobe mix.';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SeedGrabber(),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: duplicate != null
                          ? AppColors.goldSoft
                          : AppColors.sage,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      duplicate != null
                          ? 'POSSIBLE DUPLICATE'
                          : 'IDENTIFIED PIECE',
                      style: seedLabel(
                        context,
                        color: duplicate != null
                            ? AppColors.goldDark
                            : AppColors.sage,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close, color: AppColors.inkSoft),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              if (widget.imageBytes != null)
                Center(
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.bottomCenter,
                    children: [
                      Container(
                        width: 150,
                        height: 180,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: seedShadow,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Image.memory(
                          widget.imageBytes!,
                          fit: BoxFit.cover,
                        ),
                      ),
                      if (widget.confidence != null && duplicate == null)
                        Positioned(
                          bottom: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.auto_awesome,
                                  size: 13,
                                  color: AppColors.sage,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${widget.confidence}% Match',
                                  style: SeedText.caption(
                                    context,
                                  ).copyWith(color: AppColors.ink),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                headline,
                textAlign: TextAlign.center,
                style: SeedText.title(context),
              ),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  sub,
                  textAlign: TextAlign.center,
                  style: SeedText.subtitle(context),
                ),
              ),
              const SizedBox(height: 20),
              Text('NAME', style: seedLabel(context)),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                style: BlueprintText.option(context),
                decoration: seedInput(
                  context,
                  suffixIcon: const Icon(
                    Icons.edit_outlined,
                    size: 18,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text('CATEGORY', style: seedLabel(context)),
              const SizedBox(height: 10),
              SeedCategoryChips(
                selected: _category,
                onSelect: (c) => setState(() => _category = c),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text('DETECTED COLOUR', style: seedLabel(context)),
                  ),
                  Text(
                    seedColourFor(_color).label,
                    style: SeedText.caption(
                      context,
                    ).copyWith(color: AppColors.ink),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final s in _swatches)
                    SeedSwatch(
                      colour: s,
                      size: 38,
                      selected: s.name == _color,
                      onTap: () => setState(() => _color = s.name),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              SeedPrimaryButton(
                label: duplicate != null ? 'Keep both' : 'Looks right',
                icon: Icons.arrow_forward,
                onPressed: _confirm,
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton.icon(
                  onPressed: () =>
                      Navigator.of(context).pop(const SeedVerifyRemoved()),
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: AppColors.taupe,
                  ),
                  label: Text(
                    'Remove item',
                    style: SeedText.option(
                      context,
                    ).copyWith(fontSize: 13, color: AppColors.taupe),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
