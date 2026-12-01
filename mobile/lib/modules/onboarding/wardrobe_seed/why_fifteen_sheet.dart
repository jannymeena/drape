import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import 'seed_progress.dart';
import 'seed_ui.dart';

/// "Why 14 items?" (Stitch `why_15_items_bottom_sheet`, retargeted to the
/// backend's 14): the target mix, the minimum that already unlocks your own
/// wardrobe, and why it stops there.
Future<void> showWhyFifteenSheet(BuildContext context) =>
    AppBottomSheet.show<void>(
      context,
      builder: (_) => const _WhyFifteenSheet(),
    );

class _WhyFifteenSheet extends ConsumerWidget {
  const _WhyFifteenSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dresses = ref.watch(seedCountsDressesProvider);
    return AppBottomSheet(
      title: 'Why ${seedGoalFor(dresses: dresses)} items?',
      actions: SeedPrimaryButton(
        label: 'Got it',
        onPressed: () => Navigator.of(context).pop(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'An outfit needs a top, a bottom and shoes. With the mix below we '
            "can make 60+ different outfits, so your suggestions don't repeat.",
            style: SeedText.subtitle(context),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
            decoration: seedCard(context),
            child: Column(
              children: [
                for (final t in seedRows(dresses: dresses))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: context.colors.ivoryWarm,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: SeedGarmentIcon(t.category, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(t.label, style: SeedText.option(context)),
                        ),
                        Text('${t.target}', style: SeedText.cardTitle(context)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 16, color: context.colors.sage),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bags, belts and scarves are a bonus.',
                  style: SeedText.body(context).copyWith(color: context.colors.sage),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text('Can I start with fewer?', style: SeedText.cardTitle(context)),
          const SizedBox(height: 6),
          Text(
            'Yes: from ${seedMinimumText(dresses: dresses)} you can switch '
            'to your own wardrobe. Outfits just repeat more until you add '
            'the rest.',
            style: SeedText.body(context),
          ),
          const SizedBox(height: 24),
          Text('Why not more now?', style: SeedText.cardTitle(context)),
          const SizedBox(height: 6),
          Text(
            "Start with what you wear most. It's quicker, and you can add the "
            'rest any time in Wardrobe.',
            style: SeedText.body(context),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(15),
            decoration: seedCard(context, color: context.colors.ivoryDim),
            child: Row(
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 18,
                  color: context.colors.inkSoft,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Up to 30 items for now on your free plan.',
                    style: SeedText.body(context),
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
