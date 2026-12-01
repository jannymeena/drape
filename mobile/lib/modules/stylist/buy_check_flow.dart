import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/models/api_error.dart';
import '../../shared/providers/analytics_provider.dart';
import '../../shared/services/analytics/analytics_events.dart';
import '../../shared/theme/app_palette.dart';
import '../profile/screens/pro_upgrade_sheet.dart';
import 'models/stylist.dart';
import 'screens/buy_check_verdict_screen.dart';
import 'stylist_service.dart';

/// Runs one Buy or Skip check behind a "Checking…" overlay, then opens the
/// verdict. Out of checks: the Pro sheet. Returns the [ApiException] for
/// the caller to show (e.g. a link that couldn't be read), or null.
Future<ApiException?> runBuyCheck(
  BuildContext context,
  WidgetRef ref,
  Future<BuyCheck> Function(StylistService s) check, {
  String label = 'Checking it against your wardrobe…',
}) async {
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    barrierColor: context.colors.espressoDeep.withValues(alpha: 0.35),
    builder: (_) => PopScope(canPop: false, child: _Checking(label: label)),
  );
  try {
    final result = await check(ref.read(stylistServiceProvider));
    nav.pop();
    ref.invalidate(buyCheckHistoryProvider);
    ref.invalidate(stylistHomeProvider);
    if (context.mounted) {
      context.pushNamed(BuyCheckVerdictScreen.name, extra: result);
    }
    return null;
  } on ApiException catch (e) {
    nav.pop();
    if (e.statusCode == 429) {
      ref
          .read(analyticsProvider)
          .capture(AnalyticsEvents.buyDontBuyLimitReached);
      if (context.mounted) await showProUpgradeSheet(context, ref);
      return null;
    }
    return e;
  }
}

class _Checking extends StatelessWidget {
  const _Checking({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Center(
    child: Material(
      color: context.colors.white,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: context.colors.espresso),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
