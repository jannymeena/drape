import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/services/analytics/analytics_events.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/analytics_screen_view.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/drape_button.dart';
import '../../../shared/widgets/garment_placeholder.dart';
import '../models/outfit_reasoning.dart';
import '../today_service.dart';

/// "Why this outfit works", as the app's standard [AppBottomSheet]: the
/// stylist's narrative, the headline factors, item by item, and the
/// compatibility score — all from `GET /outfits/{id}/reasoning`.
Future<void> showOutfitReasoningSheet(BuildContext context, String outfitId) =>
    AppBottomSheet.show<void>(
      context,
      builder: (context) => OutfitReasoningSheet(outfitId: outfitId),
    );

class OutfitReasoningSheet extends ConsumerWidget {
  const OutfitReasoningSheet({super.key, required this.outfitId});

  final String outfitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reasoning = ref.watch(outfitReasoningProvider(outfitId));
    return AnalyticsScreenView(
      event: AnalyticsEvents.aiReasoningViewed,
      child: AppBottomSheet(
        title: 'Why this outfit works',
        heightFactor: 0.88,
        actions: DrapeButton(
          label: 'Got it',
          leading: Icon(
            Icons.check_circle_outline,
            color: context.colors.onAccent,
            size: 18,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        child: reasoning.when(
          loading: () => Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: CircularProgressIndicator(color: context.colors.espresso),
            ),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text(
              e is ApiException
                  ? e.message
                  : "We couldn't load the styling notes. Please try again.",
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          data: (data) => _ReasoningBody(data: data),
        ),
      ),
    );
  }
}

/// The pieces of a wardrobe-mode look, item by item — photo, name and why
/// the stylist picked it — opened by tapping the outfit's picture on Today.
/// Same rows as "Why this outfit works", without the narrative and score.
Future<void> showOutfitPiecesSheet(BuildContext context, String outfitId) =>
    AppBottomSheet.show<void>(
      context,
      builder: (context) => OutfitPiecesSheet(outfitId: outfitId),
    );

class OutfitPiecesSheet extends ConsumerWidget {
  const OutfitPiecesSheet({super.key, required this.outfitId});

  final String outfitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reasoning = ref.watch(outfitReasoningProvider(outfitId));
    return AnalyticsScreenView(
      event: AnalyticsEvents.outfitPiecesViewed,
      child: AppBottomSheet(
        title: 'Item by item',
        actions: DrapeButton(
          label: 'Got it',
          onPressed: () => Navigator.of(context).pop(),
        ),
        child: reasoning.when(
          loading: () => Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: CircularProgressIndicator(color: context.colors.espresso),
            ),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text(
              e is ApiException
                  ? e.message
                  : "We couldn't load the pieces. Please try again.",
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          data: (data) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 4),
              for (final item in data.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ReasoningItemRow(item: item),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReasoningBody extends StatelessWidget {
  final OutfitReasoning data;
  const _ReasoningBody({required this.data});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        _NarrativeBlock(text: data.fullText),
        if (data.factors.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: data.factors.map((f) => _FactorChip(label: f)).toList(),
          ),
        ],
        if (data.items.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(
            'Item by Item',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: context.colors.espresso),
          ),
          const SizedBox(height: 12),
          ...data.items.map(
            (i) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ReasoningItemRow(item: i),
            ),
          ),
        ],
        if (data.compatibilityScore != null) ...[
          const SizedBox(height: 24),
          _CompatibilityScore(
            score: data.compatibilityScore!,
            label: data.compatibilityLabel,
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

class _NarrativeBlock extends StatelessWidget {
  final String? text;
  const _NarrativeBlock({required this.text});

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.55);
    final body = (text == null || text!.trim().isEmpty)
        ? "We don't have a detailed breakdown for this look yet — but the pieces were chosen to work together for the occasion."
        : text!;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.ivoryDim,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(body, style: base),
    );
  }
}

class _FactorChip extends StatelessWidget {
  final String label;
  const _FactorChip({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: context.colors.tanFixed,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: context.colors.espressoDark,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// One piece of a look and why it's in it: photo (or the category
/// silhouette), name, the stylist's note. The "Item by Item" row.
class ReasoningItemRow extends StatelessWidget {
  final ReasoningItem item;
  const ReasoningItemRow({super.key, required this.item});

  /// Coloured category silhouette (the app's house placeholder) instead of a
  /// bare hanger icon when the item has no photo.
  Widget get _placeholder => GarmentPlaceholder(
    category: item.category ?? '',
    color: garmentColorFromName(item.colorName),
  );

  @override
  Widget build(BuildContext context) {
    final note = item.whyItWorks;
    return Container(
      decoration: BoxDecoration(
        color: context.colors.sand.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 56,
              height: 56,
              child: item.imageUrl == null
                  ? _placeholder
                  : CachedNetworkImage(
                      imageUrl: item.imageUrl!,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => const BrokenImageTile(),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: Theme.of(context).textTheme.titleSmall),
                if (note != null && note.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(note, style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompatibilityScore extends StatelessWidget {
  final int score;
  final String label;
  const _CompatibilityScore({required this.score, required this.label});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                'Compatibility Score',
                style: text.titleMedium?.copyWith(color: context.colors.espresso),
              ),
            ),
            Text(
              '$score/100',
              style: text.headlineSmall?.copyWith(
                color: context.colors.sage,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: score / 100,
            minHeight: 12,
            backgroundColor: context.colors.sand,
            valueColor: AlwaysStoppedAnimation(context.colors.sage),
          ),
        ),
        if (label.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            label,
            style: text.bodySmall?.copyWith(fontStyle: FontStyle.italic),
          ),
        ],
      ],
    );
  }
}
