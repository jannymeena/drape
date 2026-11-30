import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../today/models/outfit.dart';
import '../today/today_controller.dart';
import '../today/today_service.dart';
import '../wardrobe/models/wardrobe_item.dart';
import '../wardrobe/wardrobe_service.dart';

/// Favourite wardrobe items — `GET /wardrobe?is_favorite=true`.
/// AutoDispose so each visit refetches (hearts change from the Wardrobe tab).
final favouriteItemsProvider = FutureProvider.autoDispose<List<WardrobeItem>>((
  ref,
) async {
  final result = await ref
      .read(wardrobeServiceProvider)
      .getItems(isFavorite: true, limit: 200);
  return result.items;
});

/// Favourite outfits from every day — `GET /outfits/favorites`, the most
/// recently hearted first. Refetched when a heart changes on Today, so
/// both screens agree.
final favouriteOutfitsProvider = FutureProvider.autoDispose<List<Outfit>>((
  ref,
) {
  ref.watch(
    todayControllerProvider.select(
      (s) => [
        for (final o in s.dashboard?.outfits ?? const <Outfit>[])
          if (o.isFavorite) o.id,
      ].join(','),
    ),
  );
  return ref.read(todayServiceProvider).getFavouriteOutfits();
});

/// "We are learning your taste" line, from what's been saved: the most saved
/// dress level and whether the colours lean neutral. Null until there's
/// enough to say something (2+ favourites with a signal).
String? tasteInsight({
  required List<Outfit> outfits,
  required List<WardrobeItem> items,
}) {
  final formalities = <String>[
    for (final o in outfits)
      for (final i in o.items)
        if (i.formality != null) i.formality!,
    for (final i in items)
      if (i.formality != null) i.formality!,
  ];
  final colours = <String>[
    for (final o in outfits)
      for (final i in o.items)
        if (i.colorName != null) i.colorName!.toLowerCase(),
    for (final i in items)
      if (i.colorName != null) i.colorName!.toLowerCase(),
  ];
  if (outfits.length + items.length < 2) return null;

  String? topFormality;
  if (formalities.isNotEmpty) {
    final counts = <String, int>{};
    for (final f in formalities) {
      counts[f] = (counts[f] ?? 0) + 1;
    }
    topFormality = counts.entries
        .reduce((a, b) => b.value > a.value ? b : a)
        .key
        .replaceAll('_', ' ');
  }

  String? colourPhrase;
  if (colours.isNotEmpty) {
    final neutral = colours.where(_isNeutral).length;
    if (neutral / colours.length >= 0.6) {
      colourPhrase = 'neutral tones';
    } else {
      final counts = <String, int>{};
      for (final c in colours) {
        counts[c] = (counts[c] ?? 0) + 1;
      }
      final top = counts.entries
          .reduce((a, b) => b.value > a.value ? b : a)
          .key;
      colourPhrase = '$top pieces';
    }
  }

  if (topFormality == null && colourPhrase == null) return null;
  final parts = [?topFormality, ?colourPhrase];
  return 'You save ${parts.join(' and ')} the most.';
}

const _neutrals = {
  'black',
  'white',
  'ivory',
  'cream',
  'beige',
  'camel',
  'tan',
  'taupe',
  'brown',
  'chocolate',
  'espresso',
  'grey',
  'gray',
  'charcoal',
  'navy',
  'khaki',
  'stone',
  'sand',
  'off-white',
  'oatmeal',
  'nude',
};

bool _isNeutral(String colour) =>
    _neutrals.any((n) => colour == n || colour.contains(n));
