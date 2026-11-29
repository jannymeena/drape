import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/app_colors.dart';
import '../../onboarding/wardrobe_seed/seed_progress.dart';
import '../../onboarding/wardrobe_seed/seed_ui.dart';
import '../../../shared/providers/session_epoch.dart';
import '../wardrobe_service.dart';

/// Seed progress over the user's real (non-starter) items, for the starter
/// cards on Today and the Wardrobe tab. Refetches whenever the wardrobe-wide
/// count changes (every add/remove flow refreshes [wardrobeCapacityProvider]).
final starterSeedProgressProvider = FutureProvider<SeedProgress>((ref) async {
  ref.watch(sessionEpochProvider);
  ref.watch(wardrobeCapacityProvider.select((c) => c.valueOrNull?.used));
  // Same query as the seed flow's list: one page covers a seeding wardrobe.
  final result = await ref
      .read(wardrobeServiceProvider)
      .getItems(isStarter: false, limit: 200);
  return SeedProgress.of(result.items.map((i) => i.category));
});

/// The Wardrobe tab's starter-transition card: the Build My Wardrobe
/// progress (15-item ring + per-category bars over the user's real items) in
/// a compact layout, dressed in the starter banner's warm gold palette. The
/// whole card is the add button.
class StarterSeedCard extends StatelessWidget {
  const StarterSeedCard({
    super.key,
    required this.progress,
    required this.onTap,
  });

  final SeedProgress progress;
  final VoidCallback onTap;

  static const _background = Color(0xFFFFF8EC);
  static const _gold = Color(0xFFC8901C);

  @override
  Widget build(BuildContext context) {
    // A met target leaves the card entirely; only the gaps are listed.
    final rows = seedTargets
        .where((t) => t.category != 'dresses')
        .where((t) => progress.countOf(t.category) < t.target)
        .toList();
    final radius = BorderRadius.circular(12);
    return Material(
      color: _background,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: const BorderSide(color: AppColors.goldSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enable wardrobe mode',
                style: SeedText.cardTitle(context).copyWith(fontSize: 16),
              ),
              const SizedBox(height: 2),
              Text(
                'Until then, your outfits borrow from a starter wardrobe.',
                style: SeedText.detail(context),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SeedRing(
                    value: progress.total / seedGoal,
                    size: 64,
                    stroke: 4,
                    color: _gold,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${progress.total}/$seedGoal',
                          style: seedSerif(16),
                        ),
                        Text('ITEMS', style: seedLabel(context)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      children: [
                        for (final (i, t) in rows.indexed) ...[
                          if (i > 0) const SizedBox(height: 8),
                          _TargetCell(t, progress),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TargetCell extends StatelessWidget {
  const _TargetCell(this.target, this.progress);

  final SeedTarget target;
  final SeedProgress progress;

  @override
  Widget build(BuildContext context) {
    final count = progress.countOf(target.category);
    final caption = SeedText.caption(context);
    return Column(
      children: [
        Row(
          children: [
            SeedGarmentIcon(target.category, size: 14),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                target.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: caption.copyWith(color: AppColors.ink),
              ),
            ),
            Text(
              '$count/${target.target}',
              style: caption.copyWith(
                color: StarterSeedCard._gold,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        SeedBar(value: count / target.target, color: StarterSeedCard._gold),
      ],
    );
  }
}
