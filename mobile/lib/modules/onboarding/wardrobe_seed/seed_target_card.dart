import 'package:flutter/material.dart';

import '../../../shared/theme/app_palette.dart';
import '../widgets/blueprint_choice_card.dart';
import 'seed_progress.dart';
import 'seed_ui.dart';

/// The seed's progress card, shared by the hub and the batch grid: the
/// goal ring ("Starter base", 0/N: the user's rows summed) beside a bar per
/// row (tops, bottoms, shoes, outerwear, and dresses for womenswear). A row's bar and
/// counter turn green at its minimum, the ring once every minimum is met
/// (`SeedProgress.minimumMet`),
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
    final ready = progress.minimumMet;
    return Container(
      // The border is painted over the content: as a background it sat under
      // the footer strip, so the bottom corners vanished.
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BlueprintChoiceCard.line(context)),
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
                    color: context.colors.ivoryDim,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    children: [
                      SeedRing(
                        value: progress.toward / progress.goal,
                        size: 76,
                        stroke: 5,
                        color: ready ? context.colors.sage : context.colors.espresso,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${progress.toward}/${progress.goal}',
                              style: seedSerif(context, 20),
                            ),
                            Text('ITEMS', style: seedLabel(context)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.eco,
                            size: 12,
                            color: context.colors.sage,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Starter base',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: SeedText.caption(
                                context,
                              ).copyWith(color: context.colors.sage),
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
                      for (final t in progress.rows)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: _TargetRow(
                            target: t,
                            count: progress.countOf(t.category),
                            met: progress.rowMet(t),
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
  const _TargetRow({
    required this.target,
    required this.count,
    required this.met,
  });

  final SeedTarget target;
  final int count;

  /// At its minimum: bar and counter in green.
  final bool met;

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
                style: SeedText.body(context).copyWith(color: context.colors.ink),
              ),
            ),
            Text(
              '$count/${target.target}',
              style: SeedText.caption(context).copyWith(
                color: met ? context.colors.sage : context.colors.espressoDark,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SeedBar(value: shown / target.target, done: met),
      ],
    );
  }
}
