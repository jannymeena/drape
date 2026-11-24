import 'package:flutter/material.dart';

import '../../../shared/theme/app_colors.dart';
import 'seed_progress.dart';
import 'seed_ui.dart';

/// "Why 15 items?" (Stitch `why_15_items_bottom_sheet`): the target mix and
/// why it stops at 15.
Future<void> showWhyFifteenSheet(BuildContext context) =>
    showSeedSheet<void>(context, (_) => const _WhyFifteenSheet());

class _WhyFifteenSheet extends StatelessWidget {
  const _WhyFifteenSheet();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SeedGrabber(),
          Row(
            children: [
              Expanded(
                child: Text('Why 15 items?', style: SeedText.title(context)),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, color: AppColors.inkSoft),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'An outfit needs a top, a bottom and shoes. With the mix below we '
            "can make 60+ different outfits, so your suggestions don't repeat.",
            style: SeedText.subtitle(context),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
            decoration: seedCard(),
            child: Column(
              children: [
                for (final t in seedTargets)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.ivoryWarm,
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
              const Icon(Icons.auto_awesome, size: 16, color: AppColors.sage),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bags, belts and scarves are a bonus.',
                  style: SeedText.body(context).copyWith(color: AppColors.sage),
                ),
              ),
            ],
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
            decoration: seedCard(color: AppColors.ivoryDim),
            child: Row(
              children: [
                const Icon(
                  Icons.inventory_2_outlined,
                  size: 18,
                  color: AppColors.inkSoft,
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
          const SizedBox(height: 24),
          SeedPrimaryButton(
            label: 'Got it',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
