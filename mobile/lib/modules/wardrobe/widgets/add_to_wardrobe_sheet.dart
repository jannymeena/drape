import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/providers/analytics_provider.dart';
import '../../../shared/services/analytics/analytics_events.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../profile/screens/compare_plans_screen.dart';
import '../screens/batch_upload_screen.dart';
import '../screens/manual_entry_screen.dart' as wardrobe_manual;
import '../screens/scanner_screen.dart';
import 'add_to_wardrobe_chooser.dart';

/// Opens the "How would you like to add?" sheet and routes to the picked
/// add flow. Shared by the Wardrobe tab (+ button, starter card) and Today's
/// starter card; callers capture their own "tapped" event first.
Future<void> showAddToWardrobeSheet(BuildContext context, WidgetRef ref) {
  final analytics = ref.read(analyticsProvider);
  analytics.capture(AnalyticsEvents.addWardrobeChooserOpened);
  return AppBottomSheet.show<void>(
    context,
    builder: (ctx) => AppBottomSheet(
      title: AddToWardrobeChooser.title,
      // No footer bar to carry the home-indicator inset, so the body does.
      contentPadding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.paddingOf(ctx).bottom,
      ),
      child: AddToWardrobeChooser(
        // Capacity (used/remaining) deferred to SP2.
        onUpgrade: () => context.goNamed(ComparePlansScreen.name),
        onChoice: (choice) {
          analytics.capture(AnalyticsEvents.addMethodSelected, {
            'method': choice.name,
          });
          Navigator.of(ctx).pop();
          switch (choice) {
            case AddToWardrobeChoice.upload:
              context.goNamed(BatchUploadScreen.name);
            case AddToWardrobeChoice.scan:
              context.goNamed(ScannerScreen.name);
            case AddToWardrobeChoice.manual:
              context.goNamed(wardrobe_manual.ManualEntryScreen.name);
          }
        },
      ),
    ),
  );
}
