import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/garment_placeholder.dart';
import '../../today/models/day_plan.dart';
import '../../today/today_service.dart';
import '../../wardrobe/models/wardrobe_item.dart';
import '../../wardrobe/wardrobe_backgrounds.dart';
import '../../wardrobe/wardrobe_service.dart';
import '../../wardrobe/widgets/wardrobe_picture.dart';

/// The pieces to choose from: the whole wardrobe (own and starter).
final _piecesProvider = FutureProvider.autoDispose<List<WardrobeItem>>((
  ref,
) async {
  final result = await ref.read(wardrobeServiceProvider).getItems(limit: 200);
  return result.items;
});

/// Pieces that can stack in one look; every other category is one per slot.
const _stackable = {'accessories', 'bags', 'jewelry'};

/// History's "Add what you wore": pick the pieces worn on a past [day]
/// (2–6, one per slot — accessories stack) and save them as that day's
/// outfit (`POST /outfits/log-past`). Pops `true` once saved.
class LogPastOutfitSheet extends ConsumerStatefulWidget {
  const LogPastOutfitSheet({super.key, required this.day});

  final DateTime day;

  static const maxPieces = 6;

  static Future<bool?> show(BuildContext context, DateTime day) =>
      AppBottomSheet.show<bool>(
        context,
        builder: (_) => LogPastOutfitSheet(day: day),
      );

  @override
  ConsumerState<LogPastOutfitSheet> createState() => _LogPastOutfitSheetState();
}

class _LogPastOutfitSheetState extends ConsumerState<LogPastOutfitSheet> {
  /// Chosen pieces, in the order picked.
  final List<WardrobeItem> _picked = [];
  bool _saving = false;

  void _toggle(WardrobeItem item) {
    setState(() {
      if (_picked.any((p) => p.id == item.id)) {
        _picked.removeWhere((p) => p.id == item.id);
        return;
      }
      // One per slot: a second top replaces the first.
      if (!_stackable.contains(item.category)) {
        _picked.removeWhere((p) => p.category == item.category);
      }
      if (_picked.length >= LogPastOutfitSheet.maxPieces) return;
      _picked.add(item);
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(todayServiceProvider).logPastOutfit(widget.day, [
        for (final p in _picked) p.id,
      ]);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: context.colors.espressoDeep,
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final pieces = ref.watch(_piecesProvider);
    final ready = _picked.length >= 2 && !_saving;
    return AppBottomSheet(
      title: 'What did you wear?',
      actions: SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton(
          onPressed: ready ? _save : null,
          style: FilledButton.styleFrom(
            backgroundColor: context.colors.espressoDark,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Text(
            _saving
                ? 'Saving…'
                : _picked.length < 2
                ? 'Pick at least 2 pieces'
                : 'Save ${_picked.length} pieces',
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${weekdayLong(widget.day)}, ${monthShort(widget.day)} '
            '${widget.day.day} · one piece per slot',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: context.colors.inkSoft),
          ),
          const SizedBox(height: 16),
          switch (pieces) {
            AsyncData(:final value) when value.isEmpty => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Add pieces to your wardrobe first.',
                textAlign: TextAlign.center,
                style: text.bodyMedium,
              ),
            ),
            AsyncData(:final value) => GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.74,
              children: [
                for (final item in value)
                  _PieceTile(
                    item: item,
                    selected: _picked.any((p) => p.id == item.id),
                    onTap: _saving ? null : () => _toggle(item),
                  ),
              ],
            ),
            AsyncError() => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                "Couldn't load your wardrobe.",
                textAlign: TextAlign.center,
                style: text.bodyMedium,
              ),
            ),
            _ => Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: CircularProgressIndicator(color: context.colors.espresso),
              ),
            ),
          },
        ],
      ),
    );
  }
}

class _PieceTile extends StatelessWidget {
  const _PieceTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final WardrobeItem item;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: item.name,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected ? context.colors.espresso : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      WardrobePicture(
                        imageUrl: item.displayImageUrl,
                        placeholder: GarmentPlaceholder(
                          category: item.category,
                          color: garmentColorFromHex(item.colorHex),
                        ),
                        mannequinShot: item.showsMannequinShot,
                        backgroundAsset: wardrobeBackgroundFor(item.id),
                        thumbnail: true,
                      ),
                      if (selected)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: CircleAvatar(
                            radius: 11,
                            backgroundColor: context.colors.espresso,
                            child: Icon(
                              Icons.check,
                              size: 14,
                              color: context.colors.onAccent,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}
