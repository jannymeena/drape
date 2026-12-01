import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/theme/app_typography.dart';
import '../../../shared/widgets/buy_pill.dart' show openProductLink;
import '../../today/widgets/today_shop_section.dart' show ShopPick;
import '../models/stylist.dart';
import '../widgets/stylist_widgets.dart';
import 'gap_analyzer_screen.dart';

/// A Buy or Skip verdict: the piece, buy / skip with its fit score, and the
/// three reasons (pairs with your wardrobe, value, fit).
class BuyCheckVerdictScreen extends StatelessWidget {
  static const path = 'verdict';
  static const name = 'stylist_buy_check_verdict';

  const BuyCheckVerdictScreen({super.key, required this.check});

  final BuyCheck check;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = check;
    final buy = c.isBuy;
    final accent = buy ? context.colors.sage : context.colors.error;
    final price = c.priceCents == null
        ? null
        : ShopPick.formatPrice(c.priceCents!, c.currency ?? 'CAD');
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const StylistHeader(title: 'Verdict'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: context.colors.white,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                            width: 84,
                            height: 96,
                            child: ColoredBox(
                              color: context.colors.ivoryWarm,
                              child: c.imageUrl == null
                                  ? Icon(
                                      buy
                                          ? Icons.check_circle_outline
                                          : Icons.do_not_disturb_on_outlined,
                                      color: accent,
                                      size: 36,
                                    )
                                  : CachedNetworkImage(
                                      imageUrl: c.imageUrl!,
                                      fit: BoxFit.cover,
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              StylistPill(
                                buy
                                    ? 'DEFINITE BUY · ${c.score}% FIT'
                                    : 'SKIP · ${c.score}% FIT',
                                color: buy
                                    ? context.colors.sageDim
                                    : context.colors.errorContainer,
                                ink: buy
                                    ? context.colors.sage
                                    : context.colors.onErrorContainer,
                                icon: buy ? Icons.check : Icons.close,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                c.productName ??
                                    (buy
                                        ? 'Worth buying'
                                        : 'Give this one a miss'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.sectionTitle(context).copyWith(
                                  fontSize: 21,
                                ),
                              ),
                              if (price != null || c.retailer != null)
                                Text(
                                  [?price, ?c.retailer].join(' · '),
                                  style: t.bodySmall?.copyWith(
                                    color: context.colors.inkSoft,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    buy ? 'Why it works for you' : 'Why we’d skip it',
                    style: AppTypography.sectionTitle(context).copyWith(fontSize: 22),
                  ),
                  const SizedBox(height: 10),
                  if (c.gapReason.isNotEmpty)
                    _Reason(
                      icon: Icons.checkroom_outlined,
                      title: 'With your wardrobe',
                      body: c.gapReason,
                    ),
                  if (c.valueReason.isNotEmpty)
                    _Reason(
                      icon: Icons.savings_outlined,
                      title: 'Value',
                      body: c.valueReason,
                    ),
                  if (c.fitReason.isNotEmpty)
                    _Reason(
                      icon: Icons.straighten,
                      title: 'Fit',
                      body: c.fitReason,
                    ),
                  const SizedBox(height: 16),
                  if (c.sourceUrl != null && buy)
                    SizedBox(
                      height: 52,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: context.colors.espressoDark,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () => openProductLink(context, c.sourceUrl!),
                        icon: const Icon(Icons.open_in_new, size: 18),
                        label: const Text('View product'),
                      ),
                    ),
                  if (!buy)
                    SizedBox(
                      height: 52,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: context.colors.espressoDark,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () =>
                            context.pushNamed(GapAnalyzerScreen.name),
                        icon: const Icon(
                          Icons.center_focus_weak_rounded,
                          size: 18,
                        ),
                        label: const Text('See what’s missing instead'),
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => context.pop(),
                    child: const Text('Check another piece'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Reason extends StatelessWidget {
  const _Reason({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: context.colors.ivoryWarm,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: context.colors.espressoDark),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.titleSmall),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: t.bodyMedium?.copyWith(color: context.colors.inkSoft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
