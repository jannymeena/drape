import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/app_colors.dart';
import '../pro/pro_store.dart';
import '../widgets/hub_widgets.dart';
import 'pro_upgrade_sheet.dart';

/// Free vs Pro (`handoff/Profile_Settings/free_vs_pro_zoura`): the limits
/// the backend enforces on Free (`GET /billing/plans`) against Pro's
/// unlimited, with the store's prices.
class FreeVsProScreen extends ConsumerWidget {
  static const path = 'plans';
  static const name = 'profile_free_vs_pro';

  const FreeVsProScreen({super.key});

  static const _rows = {
    'outfits': ('Outfit ideas', 'Curated looks for your day'),
    'wardrobe_items': ('Wardrobe items', 'Pieces in your closet'),
    'stylist_chats': ('AI stylist chats', 'Ask your stylist anything'),
    'buy_dont_buy': ('Buy or Don’t Buy', 'Check before you buy'),
    'mix_and_match': ('Mix and match', 'Build looks around a piece'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final limits = ref.watch(planLimitsProvider);
    final store = ref.watch(proStoreProvider);
    return Scaffold(
      backgroundColor: AppColors.ivory,
      appBar: AppBar(
        backgroundColor: AppColors.ivory,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Free vs Pro',
          style: HubText.title(context).copyWith(fontSize: 17),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 54,
            child: FilledButton(
              onPressed: () => showProUpgradeSheet(context, ref),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.espressoDark,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text('Get Zoura Pro'),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            'Clear plans. No surprises.',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'See exactly what unlocks with Zoura Pro.',
            style: HubText.subtitle(context).copyWith(fontSize: 13),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _PlanHead(title: 'Free', price: r'$0', note: 'forever'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PlanHead(
                  title: 'Zoura Pro',
                  price: store.annual?.price ?? store.monthly?.price ?? '—',
                  note: store.annual != null
                      ? 'per year${store.monthly != null ? ' · or ${store.monthly!.price} monthly' : ''}'
                      : (store.monthly != null
                            ? 'per month'
                            : 'price from the store'),
                  pro: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          limits.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.espresso),
              ),
            ),
            error: (_, _) => TextButton(
              onPressed: () => ref.invalidate(planLimitsProvider),
              child: const Text("Couldn't load the plans — retry"),
            ),
            data: (rows) => Container(
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  _Row(
                    feature: 'Feature',
                    free: 'Free',
                    pro: 'Pro',
                    header: true,
                  ),
                  for (final l in rows)
                    if (_rows[l.key] case final label?)
                      _Row(
                        feature: label.$1,
                        detail: label.$2,
                        free: l.freeLabel,
                        pro: 'Unlimited',
                      ),
                  const _Row(
                    feature: 'Wardrobe Wrapped',
                    detail: 'Your year in style',
                    free: 'Included',
                    pro: 'Included',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Prices come from the App Store or Google Play. Your data is stored in Canada under PIPEDA. 🇨🇦',
            textAlign: TextAlign.center,
            style: HubText.subtitle(context),
          ),
          const SizedBox(height: 8),
          Text(
            'Cancel any time in your store settings — no cancellation fees.',
            textAlign: TextAlign.center,
            style: HubText.subtitle(context),
          ),
        ],
      ),
    );
  }
}

class _PlanHead extends StatelessWidget {
  const _PlanHead({
    required this.title,
    required this.price,
    required this.note,
    this.pro = false,
  });

  final String title;
  final String price;
  final String note;
  final bool pro;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: pro ? AppColors.espressoDark : AppColors.white,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: HubText.title(
            context,
          ).copyWith(color: pro ? AppColors.white : AppColors.ink),
        ),
        const SizedBox(height: 6),
        Text(
          price,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: pro ? AppColors.white : AppColors.ink,
          ),
        ),
        Text(
          note,
          style: HubText.subtitle(
            context,
          ).copyWith(color: pro ? AppColors.brandText : AppColors.inkSoft),
        ),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.feature,
    required this.free,
    required this.pro,
    this.detail,
    this.header = false,
  });

  final String feature;
  final String? detail;
  final String free;
  final String pro;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final style = header
        ? HubText.sectionLabel(context)
        : HubText.title(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(feature, style: style),
                if (detail != null)
                  Text(detail!, style: HubText.subtitle(context)),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              free,
              textAlign: TextAlign.center,
              style: style.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              pro,
              textAlign: TextAlign.center,
              style: style.copyWith(
                color: header ? null : AppColors.sage,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
