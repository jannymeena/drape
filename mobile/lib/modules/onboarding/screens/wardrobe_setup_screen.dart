import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_colors.dart';
import '../wardrobe_seed/photo_tips_sheet.dart';
import '../wardrobe_seed/seed_add_item_screen.dart';
import '../wardrobe_seed/seed_batch_screen.dart';
import '../wardrobe_seed/seed_flow.dart';
import '../wardrobe_seed/seed_progress.dart';
import '../wardrobe_seed/seed_scan_screen.dart';
import '../wardrobe_seed/seed_ui.dart';
import '../wardrobe_seed/why_fifteen_sheet.dart';
import '../widgets/blueprint_choice_card.dart';
import 'blueprint_reveal_screen.dart';

/// Build My Wardrobe — the last onboarding step (Stitch "Add your clothes"),
/// in the Style Blueprint's look (header, type scale, cards, sticky button).
/// The user seeds their wardrobe with ~15 real items in the target mix
/// (`seedTargets`), three ways:
///   * Upload photos → photo tips → camera roll → `SeedBatchScreen` (each
///     photo scanned and saved one by one)
///   * Scan an item → `SeedScanScreen` (live viewfinder)
///   * Add one manually → `SeedAddItemScreen`
/// "Skip for now" assigns the starter wardrobe (shop products for the user's
/// shopping style, retired as real items arrive) and ends onboarding; at 15+
/// items "Continue" ends it without one.
class WardrobeSetupScreen extends ConsumerStatefulWidget {
  static const path = '/onboarding/wardrobe-setup';
  static const name = 'wardrobe_setup';

  const WardrobeSetupScreen({super.key});

  @override
  ConsumerState<WardrobeSetupScreen> createState() =>
      _WardrobeSetupScreenState();
}

class _WardrobeSetupScreenState extends ConsumerState<WardrobeSetupScreen> {
  bool _finishing = false;
  bool _photosDenied = false;

  Future<void> _uploadPhotos() async {
    final choice = await showPhotoTipsSheet(
      context,
      photosDenied: _photosDenied,
    );
    if (!mounted || choice == null) return;
    if (choice == PhotoTipsChoice.scan) return _scan();
    final picked = await seedPickPhotos(context);
    if (!mounted) return;
    if (picked == null) {
      setState(() => _photosDenied = true);
      return _uploadPhotos();
    }
    _photosDenied = false;
    if (picked.isEmpty) return;
    await context.pushNamed(SeedBatchScreen.name, extra: picked);
  }

  /// Back to the blueprint reveal: popped when it's underneath (the normal
  /// flow pushes this step from it), opened when it isn't (a resumed session).
  void _back() {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      context.goNamed(BlueprintRevealScreen.name);
    }
  }

  Future<void> _scan() => context.pushNamed(SeedScanScreen.name);

  Future<void> _manual() => context.pushNamed(SeedAddItemScreen.name);

  Future<void> _skip() async {
    setState(() => _finishing = true);
    final ok = await SeedFlow.skip(context, ref);
    if (!ok && mounted) setState(() => _finishing = false);
  }

  Future<void> _continue() async {
    setState(() => _finishing = true);
    await SeedFlow.finish(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(seedWardrobeProvider).valueOrNull ?? const [];
    final progress = SeedProgress.of(items.map((i) => i.category));
    final busy = _finishing;
    void Function() guard(VoidCallback f) => () {
      if (!busy) f();
    };

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: AppColors.ivory,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              SeedTitledHeader(title: 'Build My Wardrobe', onBack: _back),
              Expanded(
                // The skip note is centred in whatever height is left under
                // the cards (the blueprint's centered-footer pattern); with
                // no room left it just follows them.
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Add at least $seedGoal items so your first outfits '
                              'come from your own closet.',
                              style: SeedText.subtitle(context),
                            ),
                            const SizedBox(height: 16),
                            _TargetCard(progress: progress),
                            const SizedBox(height: 28),
                            _ActionCard(
                              icon: Icons.photo_library_outlined,
                              title: 'Upload photos',
                              body: 'Pick many from your camera roll',
                              recommended: true,
                              onTap: guard(_uploadPhotos),
                            ),
                            const SizedBox(height: 10),
                            _ActionCard(
                              icon: Icons.photo_camera_outlined,
                              title: 'Scan an item',
                              body: 'Point your camera at a garment',
                              onTap: guard(_scan),
                            ),
                            const SizedBox(height: 8),
                            Center(
                              child: TextButton.icon(
                                onPressed: busy ? null : _manual,
                                icon: const Icon(
                                  Icons.add_circle_outline,
                                  size: 20,
                                  color: AppColors.ink,
                                ),
                                label: Text(
                                  'Add one manually',
                                  style: SeedText.option(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: progress.complete
                          ? const SizedBox(height: 24)
                          : Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    'You can skip this for now. Add or '
                                    'organize your clothes any time in the '
                                    'Wardrobe tab. Until then, your outfit '
                                    'ideas will use a starter wardrobe and '
                                    'shop picks.',
                                    textAlign: TextAlign.center,
                                    style: SeedText.detail(context),
                                  ),
                                  SeedSkipLink(onPressed: busy ? null : _skip),
                                ],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              SeedBottomBar(
                button: SeedPrimaryButton(
                  label: 'Continue',
                  busy: busy,
                  // Enabled at 15 items; before that, "Skip for now" above.
                  onPressed: progress.complete ? _continue : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An add option (Stitch "Upload photos" / "Scan an item"): round icon,
/// title (with the RECOMMENDED pill when [recommended]), one line of detail,
/// chevron — all vertically centred — in the blueprint card frame.
class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
    this.recommended = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;
  final bool recommended;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: BlueprintChoiceCard.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: recommended ? AppColors.espresso : AppColors.ivoryWarm,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: recommended ? AppColors.white : AppColors.espresso,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: SeedText.option(context),
                          ),
                        ),
                        if (recommended) ...[
                          const SizedBox(width: 8),
                          const _RecommendedPill(),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SeedText.detail(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, color: AppColors.taupe),
            ],
          ),
        ),
      ),
    );
  }
}

/// The design's espresso RECOMMENDED pill, beside the card title.
class _RecommendedPill extends StatelessWidget {
  const _RecommendedPill();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.espresso,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      'RECOMMENDED',
      style: seedLabel(
        context,
        color: AppColors.white,
      ).copyWith(fontSize: 9, letterSpacing: 0.8),
    ),
  );
}

/// The 0/15 ring plus per-category bars, with "Why this target mix?".
class _TargetCard extends StatelessWidget {
  const _TargetCard({required this.progress});

  final SeedProgress progress;

  @override
  Widget build(BuildContext context) {
    // The card lists the four big categories; Dresses (1) is in the sheet.
    final rows = seedTargets.where((t) => t.category != 'dresses');
    return Container(
      // The border is painted over the content: as a background it sat under
      // the "Why this target mix?" strip, so the bottom corners vanished.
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
        children: [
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
          Material(
            color: AppColors.ivoryDim,
            child: InkWell(
              onTap: () => showWhyFifteenSheet(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 16,
                      color: AppColors.espressoDark,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Why this target mix?',
                        style: SeedText.option(
                          context,
                        ).copyWith(fontSize: 13, color: AppColors.espressoDark),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Unlocks 12+ daily outfits',
                        textAlign: TextAlign.end,
                        style: SeedText.detail(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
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
