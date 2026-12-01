import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/services/session_store.dart';
import '../../today/screens/today_dashboard_screen.dart';
import '../../today/today_controller.dart';
import '../../wardrobe/image_pick.dart';
import '../../wardrobe/models/scan_detection.dart';
import '../../wardrobe/models/wardrobe_item.dart';
import '../../wardrobe/models/wardrobe_mutations.dart';
import '../../wardrobe/wardrobe_controller.dart';
import '../../wardrobe/wardrobe_service.dart';
import '../onboarding_controller.dart';
import 'seed_progress.dart';

/// How Build My Wardrobe ends — shared by the hub and the batch grid.
///
/// Registration ends here and lands on Today. The avatar steps
/// (`AvatarRevealScreen` → `ProfileCompleteScreen`) are parked out of the
/// flow for now — their routes still exist — so this does what the last of
/// them did: mark the session logged in, then open Today.
class SeedFlow {
  SeedFlow._();

  /// The wardrobe changed: refresh every count that reads it.
  static void refreshCounts(WidgetRef ref) {
    ref.invalidate(seedWardrobeProvider);
    ref.invalidate(wardrobeCapacityProvider);
    ref.invalidate(wardrobeControllerProvider);
  }

  /// Done with the seed (14+ items): start Today — weather plus one outfit
  /// call per occasion, filled one by one — then land there.
  static Future<void> finish(BuildContext context, WidgetRef ref) async {
    refreshCounts(ref);
    unawaited(ref.read(todayControllerProvider.notifier).loadFrame());
    await SessionStore.setLoggedIn(true);
    if (context.mounted) context.goNamed(TodayDashboardScreen.name);
  }

  /// "Continue with starter wardrobe": outfit ideas use a starter wardrobe (shop products for
  /// the user's shopping style, retired as real items arrive) plus whatever
  /// they've added. Returns false (and says why) if the assign failed.
  static Future<bool> skip(BuildContext context, WidgetRef ref) async {
    try {
      final result = await ref
          .read(onboardingControllerProvider.notifier)
          .assignStarterWardrobe();
      if (!context.mounted) return false;
      // An empty starter wardrobe is fine (the catalog is still being
      // tagged; the worker fills it in) — just don't announce "0 pieces".
      if (result.displayCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Added ${result.displayCount} starter pieces to your wardrobe.',
            ),
          ),
        );
      }
      await finish(context, ref);
      return true;
    } on ApiException catch (e) {
      // 503 = an older backend refusing a thin catalog (catalog_not_ready).
      // The starter wardrobe isn't the user's to wait for: go to Today, which
      // copes with nothing to dress them in yet.
      if (e.statusCode == 503) {
        if (context.mounted) await finish(context, ref);
        return true;
      }
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
      return false;
    }
  }
}

/// Adds one seed item: create, then attach its photo. A failed photo upload
/// leaves the item saved without a photo rather than failing the add (the
/// item is already real). Rethrows create errors — 429 is the free-plan cap.
Future<WardrobeItem> seedCreateItem(
  WidgetRef ref, {
  required String name,
  required String category,
  required String? color,
  required String addedVia,
  String? subcategory,
  ScanDetection? detection,
  PickedImage? image,
  double? price,
  String? notes,
}) async {
  final service = ref.read(wardrobeServiceProvider);
  final colour = color?.trim().toLowerCase();
  var item = await service.createItem(
    WardrobeItemInput(
      name: name,
      category: category,
      subcategory: subcategory,
      colorName: (colour == null || colour.isEmpty) ? null : colour,
      colorHex: (colour == null || colour.isEmpty)
          ? null
          : seedKnownHex(colour),
      pattern: detection?.pattern,
      formality: detection?.formality,
      purchasePrice: price,
      description: notes,
      addedVia: addedVia,
      aiDetection: detection,
    ),
  );
  if (image != null) {
    try {
      item = await service.addImages(item.id, [image]);
    } on ApiException {
      // Saved without its photo; the item detail screen can add one.
    }
  }
  return item;
}

/// Multi-pick from the camera roll, capped at [max]. The photos come back
/// as picked (not yet downscaled) so the batch grid opens at once; it
/// prepares each one with [seedPhotoPrepProvider] just before scanning it.
/// Null when the library is off (the picker reported no access).
Future<List<XFile>?> seedPickPhotos(
  BuildContext context, {
  int max = seedGoal,
}) async {
  final List<XFile> picked;
  try {
    picked = await pickWardrobeImageFiles();
  } on PlatformException catch (e) {
    if (e.code.contains('access_denied')) return null;
    rethrow;
  }
  if (picked.length > max) {
    picked.removeRange(max, picked.length);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Only the first $max photos were used.')),
      );
    }
  }
  return picked;
}

/// Turns a picked file into an upload-ready JPEG (≤1024px, q85).
final seedPhotoPrepProvider = Provider<Future<PickedImage> Function(XFile)>(
  (_) => preparePickedImage,
);

/// What to tell the user when a scan fails — never the server's text, which
/// for an AI failure can be the provider's raw error.
String seedScanErrorMessage(ApiException e) => switch (e.code) {
  'not_a_garment' => 'No garment detected. Point at one piece of clothing.',
  'low_confidence' => "Couldn't see that clearly. Try more light.",
  _ => "We couldn't read that photo. Please try again.",
};
