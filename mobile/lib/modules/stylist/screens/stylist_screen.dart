import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/theme/app_typography.dart';
import '../../../shared/widgets/shimmer_skeleton.dart';
import '../../../shared/widgets/tab_top_bar.dart';
import '../../profile/profile_hub_service.dart';
import '../../profile/widgets/measurements_sheet.dart';
import '../../wardrobe/image_pick.dart';
import '../models/stylist.dart';
import '../pick_photo.dart';
import '../stylist_service.dart';
import '../widgets/stylist_widgets.dart';
import 'buy_or_skip_screen.dart';
import 'gap_analyzer_screen.dart';
import 'stylist_chat_screen.dart';
import 'stylist_history_screen.dart';

/// The Stylist tab (`handoff/Stylist_Tab/stylist_tab_welcome_tools`): what
/// the stylist knows about the user, prompts to try, the Gap Analyzer and
/// Buy or Skip, today's micro-tip, and the ask bar.
class StylistScreen extends ConsumerStatefulWidget {
  static const path = '/stylist';
  static const name = 'stylist';

  const StylistScreen({super.key});

  @override
  ConsumerState<StylistScreen> createState() => _StylistScreenState();
}

class _StylistScreenState extends ConsumerState<StylistScreen> {
  final _input = TextEditingController();
  PickedImage? _photo;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _ask(String question, {PickedImage? photo}) {
    final q = question.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    context.pushNamed(
      StylistChatScreen.name,
      extra: StylistChatArgs(question: q, photo: photo),
    );
  }

  void _send() {
    final q = _input.text;
    final photo = _photo;
    _input.clear();
    setState(() => _photo = null);
    _ask(q, photo: photo);
  }

  Future<void> _camera() async {
    final (outcome, photo) = await pickStylistPhoto(context);
    if (!mounted) return;
    if (outcome == PhotoPick.denied) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Allow photo access in Settings to add a photo.'),
        ),
      );
      return;
    }
    if (photo != null) setState(() => _photo = photo);
  }

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(stylistHomeProvider);
    final h = home.valueOrNull;
    final chatsLeft = h == null
        ? null
        : allowanceLeft(h.chats, noun: 'chats', isPro: h.isPro);
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        // The ask bar floats over the page: content scrolls behind it.
        child: Stack(
          children: [
            Positioned.fill(
              child: RefreshIndicator(
                color: context.colors.espresso,
                onRefresh: () => ref.refresh(stylistHomeProvider.future),
                child: ListView(
                  padding: const EdgeInsets.only(bottom: composerClearance),
                  children: [
                    TabTopBar(
                      title: 'Stylist',
                      actions: [
                        TabTopBarAction(
                          icon: Icons.history,
                          tooltip: 'Chat history',
                          onPressed: () =>
                              context.pushNamed(StylistHistoryScreen.name),
                        ),
                      ],
                    ),
                    if (chatsLeft != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: StylistPill(chatsLeft, dot: context.colors.sage),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: home.when(
                        loading: () => const _HomeSkeleton(),
                        error: (e, _) => _HomeError(
                          message: e is ApiException ? e.message : null,
                          onRetry: () => ref.invalidate(stylistHomeProvider),
                        ),
                        data: (h) => _HomeBody(home: h, onAsk: _ask),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 12,
              child: StylistComposer(
                controller: _input,
                photo: _photo?.bytes,
                onRemovePhoto: () => setState(() => _photo = null),
                onCamera: _camera,
                onSend: _send,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeBody extends StatelessWidget {
  const _HomeBody({required this.home, required this.onAsk});

  final StylistHome home;
  final void Function(String question) onAsk;

  @override
  Widget build(BuildContext context) {
    final h = home;
    final checksLeft = h.isPro ? null : h.buyChecks.remaining;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Greeting(home: h),
        const SizedBox(height: 28),
        const StylistSectionLabel('Try asking'),
        const SizedBox(height: 12),
        for (final p in h.prompts) ...[
          _PromptRow(prompt: p, onTap: () => onAsk(p.text)),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 18),
        StylistSectionLabel(
          'Stylist tools',
          trailing: 'SPECIALIZED AI',
          trailingColor: context.colors.sage,
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _ToolCard(
                  icon: Icons.center_focus_weak_rounded,
                  title: 'Gap Analyzer',
                  body: 'Find the missing pieces that unlock more outfits.',
                  pill: h.isPro ? 'Full analysis' : 'Top gap free',
                  onTap: () => context.pushNamed(GapAnalyzerScreen.name),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _ToolCard(
                  icon: Icons.balance_rounded,
                  title: 'Buy or Skip',
                  body: 'Check a piece against your wardrobe before you buy.',
                  pill: checksLeft == null
                      ? 'Unlimited'
                      : '$checksLeft free this week',
                  onTap: () => context.pushNamed(BuyOrSkipScreen.name),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _TipCard(tip: h.tip),
      ],
    );
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting({required this.home});

  final StylistHome home;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final h = home;
    final name = h.firstName;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: context.colors.espressoDark.withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: context.colors.sand,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.auto_awesome,
                  color: context.colors.espressoDark,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name == null
                          ? 'Hi, I’m your Zoura stylist.'
                          : 'Hi $name, I’m your Zoura stylist.',
                      style: AppTypography.sectionTitle(context).copyWith(fontSize: 22),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'I know your wardrobe, measurements and personal style '
                      'palette. Ask me anything.',
                      style: t.bodyMedium?.copyWith(color: context.colors.inkSoft),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'WHAT I USE',
            style: t.labelMedium?.copyWith(
              color: context.colors.inkSoft,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _UseChip(
                icon: Icons.checkroom_outlined,
                label:
                    '${h.wardrobeCount} wardrobe item${h.wardrobeCount == 1 ? '' : 's'}',
              ),
              _MeasurementsChip(complete: h.hasMeasurements),
              if (h.palette != null)
                _UseChip(icon: Icons.palette_outlined, label: h.palette!),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Your measurements" once the set is complete (everything but weight);
/// before that, how far along it is ("4 of 8 measurements", like Profile)
/// or "Add measurements" — both open the measurements sheet.
class _MeasurementsChip extends ConsumerWidget {
  const _MeasurementsChip({required this.complete});

  final bool complete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (complete) {
      return const _UseChip(icon: Icons.straighten, label: 'Your measurements');
    }
    final added =
        ref.watch(profileHubProvider).valueOrNull?.measurementsAdded ?? 0;
    return _UseChip(
      icon: added == 0 ? Icons.add : Icons.straighten,
      label: added == 0 ? 'Add measurements' : '$added of 8 measurements',
      onTap: () => showMeasurementsSheet(context),
    );
  }
}

class _UseChip extends StatelessWidget {
  const _UseChip({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.ivoryWarm,
    borderRadius: BorderRadius.circular(999),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: context.colors.espressoDark),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: context.colors.espressoDark,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PromptRow extends StatelessWidget {
  const _PromptRow({required this.prompt, required this.onTap});

  final StylistPrompt prompt;
  final VoidCallback onTap;

  static IconData _icon(String kind) => switch (kind) {
    'occasion' => Icons.restaurant_outlined,
    'outfits' => Icons.checkroom_outlined,
    'gaps' => Icons.search,
    _ => Icons.shopping_bag_outlined,
  };

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.white,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: context.colors.ivoryWarm,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                _icon(prompt.kind),
                size: 20,
                color: context.colors.espressoDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                prompt.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(color: context.colors.ink),
              ),
            ),
            Icon(Icons.chevron_right, color: context.colors.taupe),
          ],
        ),
      ),
    ),
  );
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.pill,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String body;
  final String pill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
      color: context.colors.white,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.colors.ivoryWarm,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: context.colors.espressoDark),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: AppTypography.sectionTitle(context).copyWith(fontSize: 20),
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: t.bodySmall?.copyWith(color: context.colors.inkSoft),
              ),
              const Spacer(),
              const SizedBox(height: 12),
              StylistPill(pill, color: context.colors.sageDim, ink: context.colors.sage),
            ],
          ),
        ),
      ),
    );
  }
}

class _TipCard extends StatelessWidget {
  const _TipCard({required this.tip});

  final StylistTip tip;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.sand,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: context.colors.ivory,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.lightbulb_outline,
              color: context.colors.espressoDark,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "TODAY'S MICRO-TIP",
                  style: t.labelSmall?.copyWith(
                    color: context.colors.inkSoft,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tip.title,
                  style: AppTypography.sectionTitle(context).copyWith(fontSize: 19),
                ),
                const SizedBox(height: 2),
                Text(
                  tip.body,
                  style: t.bodySmall?.copyWith(color: context.colors.inkSoft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ShimmerSkeleton(
        height: 190,
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      SizedBox(height: 28),
      ShimmerSkeleton(width: 120, height: 12),
      SizedBox(height: 14),
      ShimmerSkeleton(
        height: 60,
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
      SizedBox(height: 10),
      ShimmerSkeleton(
        height: 60,
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
      SizedBox(height: 10),
      ShimmerSkeleton(
        height: 60,
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
    ],
  );
}

class _HomeError extends StatelessWidget {
  const _HomeError({required this.onRetry, this.message});

  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Column(
      children: [
        Icon(Icons.cloud_off_outlined, size: 36, color: context.colors.taupe),
        const SizedBox(height: 12),
        Text(
          message ?? "Couldn't reach your stylist.",
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}
