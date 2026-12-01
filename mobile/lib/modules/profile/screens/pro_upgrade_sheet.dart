import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../pro/pro_store.dart';
import '../widgets/hub_widgets.dart';
import 'free_vs_pro_screen.dart';

/// The Pro upgrade sheet (`handoff/Profile_Settings/zoura_pro_upgrade_bottom_sheet`
/// and `zoura_pro_price_loading_error_states`): what Pro unlocks, Monthly /
/// Annual at the store's own prices, the store purchase, Restore Purchases.
/// Prices only ever come from the store — while they load the plans show a
/// placeholder, and when they can't load there's no fallback price.
Future<void> showProUpgradeSheet(BuildContext context, WidgetRef ref) =>
    AppBottomSheet.show<void>(context, builder: (_) => const _ProSheet());

const proBenefits = [
  'Unlimited daily outfit ideas',
  'Unlimited wardrobe items',
  'Unlimited stylist chats',
  'Gap Analyzer any time',
  'Unlimited Buy or Don’t Buy checks',
];

class _ProSheet extends ConsumerStatefulWidget {
  const _ProSheet();

  @override
  ConsumerState<_ProSheet> createState() => _ProSheetState();
}

class _ProSheetState extends ConsumerState<_ProSheet> {
  String _plan = proAnnual;

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(proStoreProvider);
    ref.listen(proStoreProvider, (_, next) {
      if (next.justPurchased && context.mounted) {
        Navigator.of(context).pop();
        showDrapeToast(context, 'Welcome to Zoura Pro');
      } else if (next.message != null &&
          context.mounted &&
          next.status == ProStoreStatus.ready) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(next.message!)));
      }
    });
    final notifier = ref.read(proStoreProvider.notifier);
    final ready =
        store.status == ProStoreStatus.ready ||
        store.status == ProStoreStatus.purchasing;
    final failed =
        store.status == ProStoreStatus.error ||
        store.status == ProStoreStatus.unavailable;
    final chosen = store.products[_plan];

    return AppBottomSheet(
      heightFactor: 0.94,
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 54,
            child: FilledButton(
              onPressed: failed
                  ? notifier.load
                  : (ready &&
                        chosen != null &&
                        store.status != ProStoreStatus.purchasing)
                  ? () => notifier.buy(chosen)
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.fillStrong,
                disabledBackgroundColor: context.colors.taupeSoft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: store.status == ProStoreStatus.purchasing
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.colors.onAccent,
                      ),
                    )
                  : Text(failed ? 'Retry Connection' : 'Continue'),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Maybe Later',
              style: HubText.title(context).copyWith(color: context.colors.inkSoft),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: store.status == ProStoreStatus.purchasing
                    ? null
                    : notifier.restore,
                child: Text(
                  'Restore Purchases',
                  style: HubText.subtitle(context),
                ),
              ),
              Text('·', style: HubText.subtitle(context)),
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse('https://zoura.style/terms'),
                  mode: LaunchMode.externalApplication,
                ),
                child: Text('Terms', style: HubText.subtitle(context)),
              ),
              Text('·', style: HubText.subtitle(context)),
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse('https://zoura.style/privacy'),
                  mode: LaunchMode.externalApplication,
                ),
                child: Text('Privacy', style: HubText.subtitle(context)),
              ),
            ],
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '✦  ZOURA PRO',
            textAlign: TextAlign.center,
            style: HubText.sectionLabel(
              context,
            ).copyWith(color: context.colors.goldDark, letterSpacing: 2),
          ),
          const SizedBox(height: 6),
          Text(
            'Unlock your full wardrobe',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Unlimited outfits, a smarter stylist, and no weekly limits.',
            textAlign: TextAlign.center,
            style: HubText.subtitle(context).copyWith(fontSize: 13),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.colors.ivoryDim,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                for (final b in proBenefits)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle,
                          size: 18,
                          color: context.colors.sage,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            b,
                            style: HubText.title(
                              context,
                            ).copyWith(fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (failed)
            _PricesError(
              message:
                  store.message ??
                  "Couldn't load prices. Check your connection.",
            )
          else ...[
            _PlanCard(
              title: 'Monthly',
              product: store.monthly,
              loading: store.status == ProStoreStatus.loading,
              per: 'month',
              selected: _plan == proMonthly,
              onTap: () => setState(() => _plan = proMonthly),
            ),
            const SizedBox(height: 10),
            _PlanCard(
              title: 'Annual',
              product: store.annual,
              loading: store.status == ProStoreStatus.loading,
              per: 'year',
              badge: 'Best value',
              note: store.annualSavingPercent == null
                  ? null
                  : 'Save ${store.annualSavingPercent}%',
              selected: _plan == proAnnual,
              onTap: () => setState(() => _plan = proAnnual),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'Renews automatically; cancel any time in your store settings. Any free trial is shown by the store before you confirm.',
            textAlign: TextAlign.center,
            style: HubText.subtitle(context),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.pushNamed(FreeVsProScreen.name);
            },
            child: const Text('Compare Free and Pro →'),
          ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.title,
    required this.product,
    required this.loading,
    required this.per,
    required this.selected,
    required this.onTap,
    this.badge,
    this.note,
  });

  final String title;
  final ProductDetails? product;
  final bool loading;
  final String per;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final price = product?.price;
    return Material(
      color: selected
          ? (context.colors.isDark ? context.colors.ivoryHigh : const Color(0xFFFFF4EE))
          : context.colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? context.colors.espresso : context.colors.taupeSoft,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: product == null ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          title,
                          style: HubText.title(context).copyWith(fontSize: 15),
                        ),
                        if (badge != null) ...[
                          const SizedBox(width: 8),
                          HubPill(badge!, positive: true),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    if (loading)
                      Container(
                        width: 120,
                        height: 18,
                        decoration: BoxDecoration(
                          color: context.colors.ivoryWarm,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      )
                    else
                      Text(
                        price == null ? 'Not available' : '$price / $per',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    if (note != null)
                      Text(
                        note!,
                        style: HubText.subtitle(
                          context,
                        ).copyWith(color: context.colors.sage),
                      ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? context.colors.espresso : context.colors.taupe,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PricesError extends StatelessWidget {
  const _PricesError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.colors.errorContainer,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      children: [
        Icon(Icons.cloud_off, color: context.colors.onErrorContainer),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: HubText.title(
            context,
          ).copyWith(color: context.colors.onErrorContainer),
        ),
        const SizedBox(height: 4),
        Text(
          'Prices come straight from the store, so none are shown until it answers.',
          textAlign: TextAlign.center,
          style: HubText.subtitle(
            context,
          ).copyWith(color: context.colors.onErrorContainer),
        ),
      ],
    ),
  );
}
