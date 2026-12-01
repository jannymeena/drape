import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/drape_button.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../onboarding/onboarding_service.dart';
import '../../onboarding/wardrobe_seed/seed_flow.dart';
import '../../onboarding/wardrobe_seed/seed_progress.dart';
import '../../onboarding/wardrobe_seed/seed_ui.dart';
import '../../today/today_controller.dart';
import '../../../shared/providers/session_epoch.dart';
import '../wardrobe_service.dart';

/// Seed progress over the user's real (non-starter) items, for the starter
/// cards on Today and the Wardrobe tab. Refetches whenever the wardrobe-wide
/// count changes (every add/remove flow refreshes [wardrobeCapacityProvider]).
final starterSeedProgressProvider = FutureProvider<SeedProgress>((ref) async {
  ref.watch(sessionEpochProvider);
  refetchOnWardrobeCountChange(ref);
  // Same query as the seed flow's list: one page covers a seeding wardrobe.
  final result = await ref
      .read(wardrobeServiceProvider)
      .getItems(isStarter: false, limit: 200);
  return SeedProgress.of(
    result.items.map((i) => i.category),
    dresses: ref.watch(seedCountsDressesProvider),
  );
});

/// "Enable wardrobe mode" (from the minimum on): retires the starter
/// wardrobe — the backend re-checks the minimum — then refreshes what reads
/// the mode: Today's frame, the seed counts and the wardrobe lists. A
/// refusal shows its message.
Future<void> enableWardrobeMode(BuildContext context, WidgetRef ref) async {
  try {
    await ref
        .read(onboardingServiceProvider)
        .deactivateStarterWardrobe(reason: 'manual');
  } on ApiException catch (e) {
    if (context.mounted) {
      showDrapeToast(
        context,
        e.message,
        icon: Icons.info_outline,
        background: AppColors.ink,
        duration: const Duration(seconds: 4),
      );
    }
    return;
  }
  ref.invalidate(starterSeedProgressProvider);
  SeedFlow.refreshCounts(ref);
  unawaited(ref.read(todayControllerProvider.notifier).loadFrame());
  if (context.mounted) {
    showDrapeToast(
      context,
      'Wardrobe mode is on: outfits now use your pieces.',
    );
  }
}

/// The starter-transition card on Today and the Wardrobe tab ("Enable
/// wardrobe mode"): the goal ring (the user's rows summed) and a bar per row over the user's
/// own pieces, in the starter banner's warm gold. A row (bar + counter)
/// turns green at its minimum, the ring once every minimum is met; the
/// counter shows the real count against the suggestion ("10/5"). From the
/// minimum on the card offers [onEnable] ("Enable wardrobe mode") beside
/// "Add more items"; below it, the whole card is the add button.
///
/// [StarterSeedCard.grow] is the same summary in wardrobe mode ("Grow your
/// wardrobe" on the Wardrobe tab): no switch to offer, so the whole card is
/// always the add button.
class StarterSeedCard extends StatefulWidget {
  const StarterSeedCard({
    super.key,
    required this.progress,
    required this.onTap,
    this.onEnable,
  }) : title = 'Enable wardrobe mode',
       description = null;

  const StarterSeedCard.grow({
    super.key,
    required this.progress,
    required this.onTap,
  }) : title = 'Grow your wardrobe',
       description =
           'Digitize your favorite pieces to unlock personalized styling '
           'recommendations.',
       onEnable = null;

  final String title;

  /// Fixed description; null = the starter card's own (it changes at the
  /// minimum).
  final String? description;

  /// Carries the user's rows (Dresses for womenswear) and goal.
  final SeedProgress progress;

  /// Add items (the card, below the minimum; "Add more items" from it).
  final VoidCallback onTap;

  /// "Enable wardrobe mode", shown once the minimum is met; the button
  /// spins until it completes.
  final Future<void> Function()? onEnable;

  static const _background = Color(0xFFFFF8EC);
  static const _gold = Color(0xFFC8901C);

  @override
  State<StarterSeedCard> createState() => _StarterSeedCardState();
}

class _StarterSeedCardState extends State<StarterSeedCard> {
  bool _enabling = false;

  Future<void> _enable() async {
    setState(() => _enabling = true);
    try {
      await widget.onEnable!();
    } finally {
      if (mounted) setState(() => _enabling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress;
    final onTap = widget.onTap;
    final enabling = _enabling;
    final rows = progress.rows;
    final ready = progress.minimumMet;
    // The switch (and its two buttons) only on the starter card.
    final offerSwitch = ready && widget.onEnable != null;
    final radius = BorderRadius.circular(12);
    return Material(
      color: StarterSeedCard._background,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: const BorderSide(color: AppColors.goldSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: offerSwitch ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: SeedText.cardTitle(context).copyWith(fontSize: 16),
              ),
              const SizedBox(height: 2),
              Text(
                widget.description ??
                    (ready
                        ? 'You have enough to style from your own pieces. '
                              'Switch now, or add more for variety.'
                        : 'Until then, your outfits borrow from a starter '
                              'wardrobe.'),
                style: SeedText.detail(context),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SeedRing(
                    value: progress.toward / progress.goal,
                    size: 64,
                    stroke: 4,
                    color: ready ? AppColors.sage : StarterSeedCard._gold,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${progress.toward}/${progress.goal}',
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
              if (offerSwitch) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: DrapeButton.outlined(
                        label: 'Add more items',
                        onPressed: enabling ? null : onTap,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DrapeButton(
                        label: 'Enable wardrobe mode',
                        loading: enabling,
                        onPressed: enabling || widget.onEnable == null
                            ? null
                            : _enable,
                      ),
                    ),
                  ],
                ),
              ],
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
    final met = progress.rowMet(target);
    final tone = met ? AppColors.sage : StarterSeedCard._gold;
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
              style: caption.copyWith(color: tone, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 5),
        SeedBar(value: count / target.target, color: tone),
      ],
    );
  }
}
