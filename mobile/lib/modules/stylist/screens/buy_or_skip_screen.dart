import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/theme/app_typography.dart';
import '../../profile/widgets/measurements_sheet.dart';
import '../buy_check_flow.dart';
import '../models/stylist.dart';
import '../pick_photo.dart';
import '../stylist_service.dart';
import '../widgets/stylist_widgets.dart';
import 'buy_check_link_screen.dart';
import 'buy_check_verdict_screen.dart';
import 'stylist_history_screen.dart' show StylistHistoryScreen;
import '../../../shared/widgets/thumbnail_image.dart';

/// Buy or Skip (`handoff/Stylist_Tab/buy_or_don_t_buy_*`): check a piece
/// against the wardrobe from a photo or a product link before buying;
/// recent verdicts below. A refused photo permission swaps in the
/// "couldn't open your photos" card. Barcode scanning comes later.
class BuyOrSkipScreen extends ConsumerStatefulWidget {
  static const path = 'buy-or-skip';
  static const name = 'stylist_buy_or_skip';

  const BuyOrSkipScreen({super.key});

  @override
  ConsumerState<BuyOrSkipScreen> createState() => _BuyOrSkipScreenState();
}

class _BuyOrSkipScreenState extends ConsumerState<BuyOrSkipScreen> {
  bool _photosDenied = false;
  bool _hideFitNudge = false;

  Future<void> _photo() async {
    final (outcome, photo) = await pickStylistPhoto(context);
    if (!mounted) return;
    if (outcome == PhotoPick.denied) {
      setState(() => _photosDenied = true);
      return;
    }
    if (photo == null) return;
    setState(() => _photosDenied = false);
    final err = await runBuyCheck(context, ref, (s) => s.buyCheckPhoto(photo));
    if (err != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.message)));
    }
  }

  void _link() => context.pushNamed(BuyCheckLinkScreen.name);

  void _barcode() => ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Barcode scanning is coming soon — try a photo or link.'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final history = ref.watch(buyCheckHistoryProvider);
    final home = ref.watch(stylistHomeProvider).valueOrNull;
    final usage = history.valueOrNull?.usage ?? home?.buyChecks;
    final isPro = home?.isPro ?? false;
    final left = usage == null || isPro || usage.limit >= 1000000
        ? null
        : usage.remaining;
    final checks = history.valueOrNull?.checks;
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const StylistHeader(),
            Expanded(
              child: RefreshIndicator(
                color: context.colors.espresso,
                onRefresh: () => ref.refresh(buyCheckHistoryProvider.future),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                  children: [
                    if (_photosDenied)
                      const _AllowanceProtected()
                    else
                      Row(
                        children: [
                          Icon(
                            Icons.verified_outlined,
                            size: 18,
                            color: context.colors.sage,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Stylist Smart Check',
                            style: t.labelLarge?.copyWith(
                              color: context.colors.inkSoft,
                            ),
                          ),
                          const Spacer(),
                          if (left != null)
                            StylistPill(
                              '$left free this week',
                              dot: context.colors.sage,
                            ),
                        ],
                      ),
                    const SizedBox(height: 16),
                    Text(
                      'Thinking of buying something?',
                      style: AppTypography.greeting(context).copyWith(fontSize: 28),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Check it against your wardrobe before you spend.',
                      style: t.bodyLarge?.copyWith(color: context.colors.inkSoft),
                    ),
                    const SizedBox(height: 18),
                    if (_photosDenied)
                      _PhotosDenied(
                        onSettings: Geolocator.openAppSettings,
                        onLink: _link,
                        onCancel: () => setState(() => _photosDenied = false),
                      )
                    else ...[
                      _Option(
                        icon: Icons.add_a_photo_outlined,
                        title: 'Upload or snap a photo',
                        subtitle:
                            'From your camera roll, fitting room or a live snap',
                        tag: 'FASTEST',
                        onTap: _photo,
                      ),
                      _Option(
                        icon: Icons.link,
                        title: 'Paste a product link',
                        subtitle: 'From most online shops',
                        onTap: _link,
                      ),
                      _Option(
                        icon: Icons.qr_code_scanner,
                        title: 'Scan a barcode',
                        subtitle: 'In-store tags — coming soon',
                        tag: 'SOON',
                        muted: true,
                        onTap: _barcode,
                      ),
                    ],
                    if (home != null &&
                        !home.hasMeasurements &&
                        !_hideFitNudge) ...[
                      const SizedBox(height: 6),
                      _FitNudge(
                        onAdd: () => showMeasurementsSheet(context),
                        onClose: () => setState(() => _hideFitNudge = true),
                      ),
                    ],
                    const SizedBox(height: 24),
                    if (checks == null && history.isLoading)
                      Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(
                            color: context.colors.espresso,
                          ),
                        ),
                      )
                    else if (checks == null || checks.isEmpty)
                      const _NothingYet()
                    else ...[
                      Row(
                        children: [
                          Text('Recent checks', style: t.titleMedium),
                          const Spacer(),
                          Text(
                            '${checks.length} total',
                            style: t.labelMedium?.copyWith(
                              color: context.colors.taupe,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      for (final c in checks.take(10)) _RecentRow(check: c),
                    ],
                    const SizedBox(height: 18),
                    Text(
                      'Zoura weighs colour harmony, what it pairs with and '
                      'cost-per-wear before you spend.',
                      textAlign: TextAlign.center,
                      style: t.bodySmall?.copyWith(color: context.colors.inkSoft),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.lock_outline,
                          size: 14,
                          color: context.colors.taupe,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Photos are checked, never kept.',
                          style: t.bodySmall?.copyWith(color: context.colors.taupe),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.tag,
    this.muted = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? tag;
  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: context.colors.ivoryWarm,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: muted ? context.colors.taupe : context.colors.espressoDark,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: t.titleMedium?.copyWith(
                                color: muted
                                    ? context.colors.inkSoft
                                    : context.colors.ink,
                              ),
                            ),
                          ),
                          if (tag != null) ...[
                            const SizedBox(width: 8),
                            StylistPill(
                              tag!,
                              color: muted
                                  ? context.colors.ivoryWarm
                                  : context.colors.sageDim,
                              ink: muted ? context.colors.taupe : context.colors.sage,
                            ),
                          ],
                        ],
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(color: context.colors.inkSoft),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: context.colors.taupe),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FitNudge extends StatelessWidget {
  const _FitNudge({required this.onAdd, required this.onClose});

  final VoidCallback onAdd;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: context.colors.ivoryWarm,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(Icons.straighten, color: context.colors.espressoDark),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Want tailored fit advice too? Add your key measurements.',
              style: t.bodyMedium?.copyWith(color: context.colors.ink),
            ),
          ),
          TextButton(onPressed: onAdd, child: const Text('Add')),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: onClose,
            icon: Icon(Icons.close, size: 18, color: context.colors.taupe),
          ),
        ],
      ),
    );
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.check});

  final BuyCheck check;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = check;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => context.pushNamed(BuyCheckVerdictScreen.name, extra: c),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: ColoredBox(
                      color: context.colors.ivoryWarm,
                      child: c.imageUrl == null
                          ? Icon(
                              c.source == 'link'
                                  ? Icons.link
                                  : Icons.photo_outlined,
                              color: context.colors.taupe,
                            )
                          : ThumbnailImage(
                              imageUrl: c.imageUrl!,
                              fit: BoxFit.cover,
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.productName ??
                            (c.source == 'link'
                                ? 'Online find'
                                : 'Photo check'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.titleSmall,
                      ),
                      Text(
                        '${c.summary.isEmpty ? '' : '${c.summary} · '}'
                        '${StylistHistoryScreen.ago(c.createdAt)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(color: context.colors.inkSoft),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StylistPill(
                  c.isBuy ? 'BUY' : 'SKIP',
                  color: c.isBuy ? context.colors.sage : context.colors.error,
                  ink: context.colors.onAccent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NothingYet extends StatelessWidget {
  const _NothingYet();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: context.colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: context.colors.ivoryWarm,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.sell_outlined,
                  size: 40,
                  color: context.colors.espresso,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Nothing evaluated yet',
                style: AppTypography.sectionTitle(context).copyWith(
                  fontSize: 22,
                  fontStyle: FontStyle.italic,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Test your first piece in seconds. We weigh colour harmony, '
                'silhouette and cost-per-wear alongside your existing pieces.',
                textAlign: TextAlign.center,
                style: t.bodyMedium?.copyWith(color: context.colors.inkSoft),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'HOW VERDICTS WORK',
          style: t.labelMedium?.copyWith(
            color: context.colors.inkSoft,
            letterSpacing: 1.6,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _HowCard(
                tag: 'DEFINITE BUY',
                color: context.colors.sage,
                icon: Icons.add_link,
                body:
                    'Pairs with lots of what you own — more outfits for one piece.',
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: _HowCard(
                tag: 'SKIP',
                color: context.colors.error,
                icon: Icons.content_copy_outlined,
                body: 'Duplicates what you have, or pairs with little of it.',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HowCard extends StatelessWidget {
  const _HowCard({
    required this.tag,
    required this.color,
    required this.icon,
    required this.body,
  });

  final String tag;
  final Color color;
  final IconData icon;
  final String body;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: context.colors.white,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StylistPill(tag, color: color, ink: context.colors.onAccent),
        const SizedBox(height: 12),
        Icon(icon, color: color),
        const SizedBox(height: 6),
        Text(
          body,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.colors.inkSoft),
        ),
      ],
    ),
  );
}

class _AllowanceProtected extends StatelessWidget {
  const _AllowanceProtected();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.sageDim,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(Icons.verified_user_outlined, color: context.colors.sage),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ALLOWANCE PROTECTED',
                  style: t.labelSmall?.copyWith(
                    color: context.colors.sage,
                    letterSpacing: 1.2,
                  ),
                ),
                Text(
                  'No check used — your weekly allowance is untouched.',
                  style: t.bodyMedium?.copyWith(color: context.colors.ink),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotosDenied extends StatelessWidget {
  const _PhotosDenied({
    required this.onSettings,
    required this.onLink,
    required this.onCancel,
  });

  final VoidCallback onSettings;
  final VoidCallback onLink;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: context.colors.errorContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.no_photography_outlined,
              color: context.colors.error,
              size: 32,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            "We couldn't open your photos",
            textAlign: TextAlign.center,
            style: AppTypography.sectionTitle(context).copyWith(fontSize: 22),
          ),
          const SizedBox(height: 8),
          Text(
            'Zoura needs photo or camera access to check a piece against your '
            'wardrobe. Only the photo you pick is used, and it isn’t kept.',
            textAlign: TextAlign.center,
            style: t.bodyMedium?.copyWith(color: context.colors.inkSoft),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.fillStrong,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: onSettings,
              icon: const Icon(Icons.settings_outlined),
              label: const Text('Open Settings'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.ivoryWarm,
                foregroundColor: context.colors.espressoDark,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: onLink,
              icon: const Icon(Icons.link),
              label: const Text('Paste a Product Link Instead'),
            ),
          ),
          TextButton(onPressed: onCancel, child: const Text('Cancel')),
        ],
      ),
    );
  }
}
