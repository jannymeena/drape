import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_palette.dart';
import '../wardrobe_seed/photo_tips_sheet.dart';
import '../wardrobe_seed/seed_add_item_screen.dart';
import '../wardrobe_seed/seed_batch_screen.dart';
import '../wardrobe_seed/seed_flow.dart';
import '../wardrobe_seed/seed_progress.dart';
import '../wardrobe_seed/seed_scan_screen.dart';
import '../wardrobe_seed/seed_target_card.dart';
import '../wardrobe_seed/seed_ui.dart';
import '../wardrobe_seed/why_fifteen_sheet.dart';
import '../widgets/blueprint_choice_card.dart';
import 'blueprint_reveal_screen.dart';

/// Build My Wardrobe — the last onboarding step (Stitch "Add your clothes"),
/// in the Style Blueprint's look (header, type scale, cards, sticky button).
/// The user seeds their wardrobe with real items in their rows' mix
/// (`seedTargets`), three ways:
///   * Upload photos → photo tips → camera roll → `SeedBatchScreen` (each
///     photo scanned and saved one by one)
///   * Scan an item → `SeedScanScreen` (live viewfinder)
///   * Add one manually → `SeedAddItemScreen`
/// "Continue with starter wardrobe" assigns the starter wardrobe (shop products for the user's
/// shopping style, retired as real items arrive) and ends onboarding; from
/// the minimum (2 tops + 2 bottoms, or 2 dresses for womenswear) "Continue"
/// ends it without one — the user's own wardrobe. Both are offered until the
/// suggested 14.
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
    final picked = await seedPickPhotos(
      context,
      max: seedGoalFor(dresses: ref.read(seedCountsDressesProvider)),
    );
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
    final dresses = ref.watch(seedCountsDressesProvider);
    final progress = SeedProgress.of(
      items.map((i) => i.category),
      dresses: dresses,
    );
    final busy = _finishing;
    void Function() guard(VoidCallback f) => () {
      if (!busy) f();
    };

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: context.colors.ivory,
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
                              'Add at least '
                              '${seedMinimumText(dresses: dresses)} so your '
                              'outfits come from your own closet. '
                              '${progress.goal} '
                              'pieces give them real variety.',
                              style: SeedText.subtitle(context),
                            ),
                            const SizedBox(height: 16),
                            SeedTargetCard(
                              progress: progress,
                              footer: const _WhyStrip(),
                            ),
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
                                icon: Icon(
                                  Icons.add_circle_outline,
                                  size: 20,
                                  color: context.colors.ink,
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
                                  SeedSkipLink(
                                    label: 'Continue with starter wardrobe',
                                    onPressed: busy ? null : _skip,
                                  ),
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
                  // Enabled at the minimum; "Continue with starter wardrobe"
                  // stays on offer until the suggested 14.
                  onPressed: progress.minimumMet ? _continue : null,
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
      color: context.colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: BlueprintChoiceCard.line(context)),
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
                  color: recommended ? context.colors.espresso : context.colors.ivoryWarm,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: recommended ? context.colors.onAccent : context.colors.espresso,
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
              Icon(Icons.chevron_right, color: context.colors.taupe),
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
      color: context.colors.espresso,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      'RECOMMENDED',
      style: seedLabel(
        context,
        color: context.colors.white,
      ).copyWith(fontSize: 9, letterSpacing: 0.8),
    ),
  );
}

/// The hub's footer strip on the progress card: opens "Why N items?" (N = their goal).
class _WhyStrip extends StatelessWidget {
  const _WhyStrip();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.ivoryDim,
      child: InkWell(
        onTap: () => showWhyFifteenSheet(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
          child: Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 16,
                color: context.colors.espressoDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Why this target mix?',
                  style: SeedText.option(
                    context,
                  ).copyWith(fontSize: 13, color: context.colors.espressoDark),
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
    );
  }
}
