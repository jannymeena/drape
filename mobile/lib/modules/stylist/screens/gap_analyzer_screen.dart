import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/theme/app_typography.dart';
import '../../../shared/widgets/shimmer_skeleton.dart';
import '../../profile/screens/pro_upgrade_sheet.dart';
import '../../shop/models/browse.dart';
import '../../shop/screens/shop_feed_screen.dart';
import '../../shop/shop_browse_controller.dart';
import '../../wardrobe/screens/wardrobe_screen.dart';
import '../../wardrobe/widgets/add_to_wardrobe_sheet.dart';
import '../models/stylist.dart';
import '../stylist_service.dart';
import '../widgets/stylist_widgets.dart';

/// Gap Analyzer (`handoff/Stylist_Tab/gap_analyzer_*`): the wardrobe's
/// versatility score, the pieces worth adding (each with what it unlocks and
/// a way to shop it) and what the user already has plenty of. Under 10
/// pieces it asks for more first.
class GapAnalyzerScreen extends ConsumerWidget {
  static const path = 'gap-analyzer';
  static const name = 'stylist_gap_analyzer';

  const GapAnalyzerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(gapAnalyzerProvider);
    return Scaffold(
      backgroundColor: AppColors.ivory,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const StylistHeader(),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.espresso,
                onRefresh: () => ref.refresh(gapAnalyzerProvider.future),
                child: async.when(
                  loading: () => const _Loading(),
                  error: (e, _) => _Recovery(
                    offline:
                        e is ApiException &&
                        (e.code == 'network' || e.code == 'timeout'),
                    onRetry: () => ref.invalidate(gapAnalyzerProvider),
                  ),
                  data: (g) =>
                      g.ready ? _Result(analysis: g) : _NotEnough(analysis: g),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopRow extends StatelessWidget {
  const _TopRow({required this.label, required this.icon, this.pill, this.dot});

  final String label;
  final IconData icon;
  final String? pill;
  final Color? dot;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      children: [
        if (dot != null)
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          )
        else ...[
          Icon(icon, size: 18, color: AppColors.inkSoft),
          const SizedBox(width: 8),
        ],
        Text(
          label.toUpperCase(),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: dot ?? AppColors.inkSoft,
            letterSpacing: 1.4,
          ),
        ),
        const Spacer(),
        if (pill != null) StylistPill(pill!, icon: Icons.auto_awesome_outlined),
      ],
    ),
  );
}

// ─── Result ──────────────────────────────────────────────────────────────────

class _Result extends ConsumerWidget {
  const _Result({required this.analysis});

  final GapAnalyzer analysis;

  void _findOptions(BuildContext context, WidgetRef ref, String category) {
    ref
        .read(shopBrowseProvider.notifier)
        .setFilters(ShopFilters(categories: {category}));
    context.goNamed(ShopFeedScreen.name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final g = analysis;
    final count = g.gaps.length + g.hiddenGaps;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        _TopRow(
          label: 'Diagnostic active',
          icon: Icons.insights,
          dot: AppColors.sage,
          pill: g.hiddenGaps > 0 ? 'Top gap free' : null,
        ),
        _ScoreCard(analysis: g),
        const SizedBox(height: 28),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                "What's missing",
                style: AppTypography.sectionTitle.copyWith(fontSize: 28),
              ),
            ),
            Text(
              count == 0
                  ? 'NO GAPS'
                  : '$count GAP${count == 1 ? '' : 'S'} IDENTIFIED',
              style: t.labelSmall?.copyWith(
                color: AppColors.taupeSoft,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          count == 0
              ? 'Your wardrobe covers what most weeks need. Nice work.'
              : 'Bridge pieces that unlock more outfits from what you already own.',
          style: t.bodyMedium?.copyWith(color: AppColors.inkSoft),
        ),
        const SizedBox(height: 16),
        for (final gap in g.gaps) ...[
          _GapCard(
            gap: gap,
            onFind: () => _findOptions(context, ref, gap.category),
          ),
          const SizedBox(height: 14),
        ],
        if (g.hiddenGaps > 0)
          _LockedCard(
            count: g.hiddenGaps,
            onUnlock: () => showProUpgradeSheet(context, ref),
          ),
        if (g.plenty.isNotEmpty) ...[
          const SizedBox(height: 14),
          _PlentyCard(plenty: g.plenty),
        ],
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.verified_user_outlined,
              size: 14,
              color: AppColors.taupe,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Worked out from your wardrobe — no AI, nothing shared.',
                style: t.bodySmall?.copyWith(color: AppColors.taupe),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.analysis});

  final GapAnalyzer analysis;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final g = analysis;
    final score = g.score ?? 0;
    final after = g.scoreAfter ?? score;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.espressoDark.withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                SizedBox(
                  width: 100,
                  height: 100,
                  child: CustomPaint(
                    painter: _Ring(score / 100),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$score',
                            style: AppTypography.greeting.copyWith(
                              fontSize: 34,
                            ),
                          ),
                          Text(
                            '/100',
                            style: t.labelSmall?.copyWith(
                              color: AppColors.taupe,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CAPSULE EFFICIENCY',
                        style: t.labelSmall?.copyWith(
                          color: AppColors.sage,
                          letterSpacing: 1.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Wardrobe versatility',
                        style: AppTypography.sectionTitle.copyWith(
                          fontSize: 21,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Based on the ${g.itemCount} pieces in your wardrobe.',
                        style: t.bodySmall?.copyWith(color: AppColors.inkSoft),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (g.keyPieces > 0 && after > score)
            Container(
              color: AppColors.ivoryDim,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  const Icon(
                    Icons.trending_up,
                    size: 18,
                    color: AppColors.sage,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: t.bodySmall?.copyWith(color: AppColors.inkSoft),
                        children: [
                          const TextSpan(text: 'Adding '),
                          TextSpan(
                            text:
                                '${g.keyPieces} key piece${g.keyPieces == 1 ? '' : 's'}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const TextSpan(text: ' lifts versatility to '),
                          TextSpan(
                            text: '$after%',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.sage,
                            ),
                          ),
                          const TextSpan(text: '.'),
                        ],
                      ),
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

class _Ring extends CustomPainter {
  _Ring(this.value);

  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.width * 0.075;
    final track = Paint()
      ..color = AppColors.sand
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final arc = Paint()
      ..color = AppColors.espressoDark
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(r, 0, 2 * math.pi, false, track);
    canvas.drawArc(
      r,
      -math.pi / 2,
      2 * math.pi * value.clamp(0, 1),
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_Ring old) => old.value != value;
}

class _GapCard extends StatelessWidget {
  const _GapCard({required this.gap, required this.onFind});

  final AnalyzerGap gap;
  final VoidCallback onFind;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final high = gap.priority == 'high';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StylistPill(
                high ? 'HIGH PRIORITY' : 'MEDIUM PRIORITY',
                color: high ? AppColors.tanFixed : AppColors.ivoryWarm,
                ink: high ? AppColors.espresso : AppColors.inkSoft,
              ),
              const Spacer(),
              Text(
                gap.label.toUpperCase(),
                style: t.labelSmall?.copyWith(
                  color: AppColors.inkSoft,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 72,
                  height: 80,
                  child: ColoredBox(
                    color: AppColors.ivoryWarm,
                    child: gap.imageUrl == null
                        ? const Icon(
                            Icons.checkroom_outlined,
                            color: AppColors.taupe,
                          )
                        : CachedNetworkImage(
                            imageUrl: gap.imageUrl!,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => const Icon(
                              Icons.checkroom_outlined,
                              color: AppColors.taupe,
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      gap.title,
                      style: AppTypography.sectionTitle.copyWith(fontSize: 19),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      gap.reason,
                      style: t.bodySmall?.copyWith(color: AppColors.inkSoft),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (gap.outfitsUnlocked > 1) ...[
            const SizedBox(height: 12),
            StylistPill(
              '+${gap.outfitsUnlocked} potential outfits',
              icon: Icons.bolt,
              color: AppColors.ivoryWarm,
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppColors.ivoryHigh),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                foregroundColor: AppColors.espressoDark,
              ),
              onPressed: onFind,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Find Options'),
                  SizedBox(width: 6),
                  Icon(Icons.arrow_forward, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LockedCard extends StatelessWidget {
  const _LockedCard({required this.count, required this.onUnlock});

  final int count;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.tanFixed.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock_outline, color: AppColors.espresso),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '$count more gap${count == 1 ? '' : 's'} found. Zoura Pro shows the full analysis.',
              style: t.bodyMedium?.copyWith(color: AppColors.espressoDark),
            ),
          ),
          TextButton(onPressed: onUnlock, child: const Text('Unlock')),
        ],
      ),
    );
  }
}

class _PlentyCard extends StatelessWidget {
  const _PlentyCard({required this.plenty});

  final List<(String, int)> plenty;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.ivoryWarm,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_outline,
                color: AppColors.sage,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                'You already have plenty of',
                style: AppTypography.sectionTitle.copyWith(fontSize: 18),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, n) in plenty)
                StylistPill(
                  '$label ($n)',
                  color: AppColors.sand,
                  ink: AppColors.espressoDark,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Not enough pieces yet ───────────────────────────────────────────────────

class _NotEnough extends ConsumerWidget {
  const _NotEnough({required this.analysis});

  final GapAnalyzer analysis;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final g = analysis;
    final more = g.minItems - g.itemCount;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
      children: [
        const _TopRow(label: 'Wardrobe analysis', icon: Icons.insights),
        const SizedBox(height: 8),
        Center(
          child: Container(
            width: 150,
            height: 150,
            decoration: const BoxDecoration(
              color: AppColors.sand,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.checkroom_outlined,
              size: 56,
              color: AppColors.espresso,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Add ${g.minItems} items so I can find your gaps',
          textAlign: TextAlign.center,
          style: AppTypography.greeting.copyWith(fontSize: 28),
        ),
        const SizedBox(height: 12),
        Text(
          'The Gap Analyzer compares combinations across your wardrobe to find '
          'the bridge pieces worth adding. It needs at least ${g.minItems} of '
          'your own pieces to find meaningful gaps.',
          textAlign: TextAlign.center,
          style: t.bodyLarge?.copyWith(color: AppColors.inkSoft),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Current wardrobe depth', style: t.titleMedium),
                  ),
                  Text(
                    '${g.itemCount} of ${g.minItems} items',
                    style: t.titleMedium?.copyWith(color: AppColors.espresso),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: (g.itemCount / g.minItems).clamp(0, 1),
                  minHeight: 10,
                  backgroundColor: AppColors.ivoryWarm,
                  color: AppColors.espressoDark,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 16,
                    color: AppColors.taupe,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$more more piece${more == 1 ? '' : 's'} needed'
                      '${(g.neededHint ?? '').isEmpty ? '' : ' (${g.neededHint})'}',
                      style: t.bodySmall?.copyWith(color: AppColors.inkSoft),
                    ),
                  ),
                ],
              ),
              if (g.samples.isNotEmpty) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (final s in g.samples)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ColoredBox(
                                    color: AppColors.ivoryWarm,
                                    child: s.imageUrl == null
                                        ? const Icon(
                                            Icons.checkroom_outlined,
                                            color: AppColors.taupe,
                                          )
                                        : CachedNetworkImage(
                                            imageUrl: s.imageUrl!,
                                            fit: BoxFit.cover,
                                          ),
                                  ),
                                  Positioned(
                                    right: 4,
                                    bottom: 4,
                                    child: StylistPill(
                                      s.label,
                                      color: AppColors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.ivoryDim,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.auto_awesome, color: AppColors.espresso),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  "Once unlocked, you'll see your wardrobe versatility score and "
                  'the missing staples that fit what you already own.',
                  style: t.bodyMedium?.copyWith(color: AppColors.inkSoft),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 54,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.espressoDark,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: () => showAddToWardrobeSheet(context, ref),
            icon: const Icon(Icons.add),
            label: const Text('Add Items'),
          ),
        ),
        TextButton(
          onPressed: () => context.goNamed(WardrobeScreen.name),
          child: const Text('Browse Wardrobe →'),
        ),
      ],
    );
  }
}

// ─── Loading / error ─────────────────────────────────────────────────────────

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.espresso,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Spotting layering bottlenecks…', style: t.titleSmall),
                    Text(
                      'Checking pairings and category coverage',
                      style: t.bodySmall?.copyWith(color: AppColors.taupe),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const ShimmerSkeleton(
          height: 140,
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
        const SizedBox(height: 24),
        for (var i = 0; i < 3; i++) ...[
          const ShimmerSkeleton(
            height: 200,
            borderRadius: BorderRadius.all(Radius.circular(22)),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

class _Recovery extends StatelessWidget {
  const _Recovery({required this.offline, required this.onRetry});

  final bool offline;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
      children: [
        const _TopRow(
          label: 'Session recovery',
          icon: Icons.restore,
          dot: AppColors.gold,
        ),
        const SizedBox(height: 12),
        Center(
          child: Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              color: AppColors.tanFixed.withValues(alpha: 0.6),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.sync_problem_rounded,
              size: 48,
              color: AppColors.gold,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          "Couldn't finish the analysis",
          textAlign: TextAlign.center,
          style: AppTypography.greeting.copyWith(fontSize: 28),
        ),
        const SizedBox(height: 10),
        Text(
          offline
              ? "We couldn't reach Zoura. Your wardrobe is safe — check your "
                    'connection and try again.'
              : 'Something interrupted the analysis. Your wardrobe is safe — '
                    'try again in a moment.',
          textAlign: TextAlign.center,
          style: t.bodyLarge?.copyWith(color: AppColors.inkSoft),
        ),
        const SizedBox(height: 28),
        SizedBox(
          height: 54,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.espressoDark,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Try Again'),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 54,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.ivoryWarm,
              foregroundColor: AppColors.espressoDark,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: () => context.pop(),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const Text('Back to Stylist'),
          ),
        ),
      ],
    );
  }
}
