import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_item.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_mutations.dart';
import 'package:mobile/modules/wardrobe/screens/wardrobe_screen.dart';
import 'package:mobile/modules/wardrobe/wardrobe_service.dart';

/// Switching chips only changes the grid area: the starter progress card and the grow card stay put — on Favorites too, and while
/// the new chip is still loading.
class _Service extends WardrobeService {
  _Service() : super(Dio());

  final gates = <String, Completer<void>>{};
  final starter = [
    for (var i = 0; i < 3; i++)
      WardrobeItem(
        id: 's$i',
        name: 'Starter $i',
        category: 'tops',
        wornCount: 0,
        isFavorite: false,
        isStarterWardrobe: true,
        addedVia: 'starter_seed',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
  ];

  @override
  Future<WardrobeListResult> getItems({
    String? category,
    bool? isFavorite,
    bool? isStarter,
    int limit = 50,
    int offset = 0,
  }) async {
    final key = isFavorite == true ? 'favorites' : (category ?? 'all');
    await gates[key]?.future;
    // The starter card's seed counts ask for real items only: there are none.
    final items = key == 'all' && isStarter != false
        ? starter
        : const <WardrobeItem>[];
    return WardrobeListResult(items: items, total: items.length, limit: limit, offset: offset);
  }
}

void main() {
  testWidgets('banners and the grow card survive a switch to Favorites',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final service = _Service();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        wardrobeServiceProvider.overrideWithValue(service),
        wardrobeCapacityProvider.overrideWith(
          (_) async => const WardrobeCapacity(used: 0, isPro: false, visibleTotal: 3),
        ),
      ],
      child: const MaterialApp(home: WardrobeScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Until then, your outfits borrow from a starter wardrobe.'), findsOneWidget);
    expect(find.text('Grow Your Wardrobe'), findsOneWidget);

    service.gates['favorites'] = Completer<void>();
    await tester.tap(find.text('Favorites'));
    await tester.pump();
    // Favorites still loading: only the grid area changed.
    expect(find.text('Until then, your outfits borrow from a starter wardrobe.'), findsOneWidget);
    expect(find.text('Grow Your Wardrobe'), findsOneWidget);
    expect(find.text('No favorites yet'), findsNothing);

    service.gates['favorites']!.complete();
    await tester.pumpAndSettle();
    expect(find.text('No favorites yet'), findsOneWidget);
    expect(find.text('Until then, your outfits borrow from a starter wardrobe.'), findsOneWidget);
    expect(find.text('Grow Your Wardrobe'), findsOneWidget);
  });

  testWidgets('search hides until the search icon, and clears on close',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        wardrobeServiceProvider.overrideWithValue(_Service()),
        wardrobeCapacityProvider.overrideWith(
          (_) async => const WardrobeCapacity(used: 0, isPro: false, visibleTotal: 3),
        ),
      ],
      child: const MaterialApp(home: WardrobeScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Insights'), findsNothing);
    expect(find.text('Search your pieces...'), findsNothing);

    await tester.tap(find.byTooltip('Search your pieces'));
    await tester.pumpAndSettle();
    expect(find.text('Search your pieces...'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Starter 1');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    // Closing cleared the search: every piece is back.
    expect(find.text('Starter 0'), findsOneWidget);
  });
}
