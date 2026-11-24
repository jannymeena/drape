import 'package:flutter/material.dart';

import '../../../shared/theme/app_colors.dart';
import '../widgets/blueprint_choice_card.dart';
import 'seed_progress.dart';
import 'seed_ui.dart';

/// The seed's progress card, shared by the hub and the batch grid: the
/// 0/15 ring ("Starter base") beside a bar per big category (tops, bottoms,
/// shoes, outerwear — Dresses' one slot is in the "Why 15 items?" sheet),
/// with an optional [header] above (the batch grid's headline) and
/// [footer] strip below (the hub's "Why this target mix?").
class SeedTargetCard extends StatelessWidget {
  const SeedTargetCard({
    super.key,
    required this.progress,
    this.header,
    this.footer,
  });

  final SeedProgress progress;
  final Widget? header;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final rows = seedTargets.where((t) => t.category != 'dresses');
    return Container(
      // The border is painted over the content: as a background it sat under
      // the footer strip, so the bottom corners vanished.
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BlueprintChoiceCard.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header case final h?)
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 15, 15, 0),
              child: h,
            ),
          Padding(
            padding: const EdgeInsets.all(15),
            child: Row(
              children: [
                Container(
                  width: 112,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: AppColors.ivoryDim,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    children: [
                      SeedRing(
                        value: progress.total / seedGoal,
                        size: 76,
                        stroke: 5,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${progress.total}/$seedGoal',
                              style: seedSerif(20),
                            ),
                            Text('ITEMS', style: seedLabel(context)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.eco,
                            size: 12,
                            color: AppColors.sage,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Starter base',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: SeedText.caption(
                                context,
                              ).copyWith(color: AppColors.sage),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    children: [
                      for (final t in rows)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: _TargetRow(
                            target: t,
                            count: progress.countOf(t.category),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ?footer,
        ],
      ),
    );
  }
}

class _TargetRow extends StatelessWidget {
  const _TargetRow({required this.target, required this.count});

  final SeedTarget target;
  final int count;

  @override
  Widget build(BuildContext context) {
    final shown = count > target.target ? target.target : count;
    return Column(
      children: [
        Row(
          children: [
            SeedGarmentIcon(target.category, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                target.label,
                style: SeedText.body(context).copyWith(color: AppColors.ink),
              ),
            ),
            Text(
              '$count/${target.target}',
              style: SeedText.caption(context).copyWith(
                color: AppColors.espressoDark,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SeedBar(value: shown / target.target, done: count >= target.target),
      ],
    );
  }
}
