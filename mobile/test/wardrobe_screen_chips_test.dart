import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_item.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_mutations.dart';
import 'package:mobile/modules/wardrobe/screens/wardrobe_screen.dart';
import 'package:mobile/modules/wardrobe/wardrobe_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Switching chips only changes the grid area: the starter progress card
/// stays put — on Favorites too, and while the new chip is still loading.
/// In starter mode there's no "Grow your wardrobe" card: the starter card
/// already summarises the user's pieces.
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

/// Wardrobe mode: three of the user's own pieces, no starter ones.
class _OwnService extends WardrobeService {
  _OwnService() : super(Dio());

  WardrobeItem _item(String id, String category) => WardrobeItem(
        id: id,
        name: 'Mine $id',
        category: category,
        wornCount: 0,
        isFavorite: false,
        isStarterWardrobe: false,
        addedVia: 'manual',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );

  @override
  Future<WardrobeListResult> getItems({
    String? category,
    bool? isFavorite,
    bool? isStarter,
    int limit = 50,
    int offset = 0,
  }) async {
    final items = isFavorite == true || (category != null && category != 'all')
        ? const <WardrobeItem>[]
        : [_item('t1', 'tops'), _item('t2', 'tops'), _item('b1', 'bottoms')];
    return WardrobeListResult(items: items, total: items.length, limit: limit, offset: offset);
  }
}

void main() {
  // Nothing kept on the phone from an earlier visit: the first load runs.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('banners survive a switch to Favorites; no grow card in starter mode',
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
    expect(find.text('Grow your wardrobe'), findsNothing);

    service.gates['favorites'] = Completer<void>();
    await tester.tap(find.text('Favorites'));
    await tester.pump();
    // Favorites still loading: the banner stays; no grow card under the spinner.
    expect(find.text('Until then, your outfits borrow from a starter wardrobe.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Grow your wardrobe'), findsNothing);
    expect(find.text('No favorites yet'), findsNothing);

    service.gates['favorites']!.complete();
    await tester.pumpAndSettle();
    expect(find.text('No favorites yet'), findsOneWidget);
    expect(find.text('Until then, your outfits borrow from a starter wardrobe.'), findsOneWidget);
    expect(find.text('Grow your wardrobe'), findsNothing);
  });

  testWidgets('wardrobe mode: the grow card summarises the user\'s pieces',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final service = _OwnService();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        wardrobeServiceProvider.overrideWithValue(service),
        wardrobeCapacityProvider.overrideWith(
          (_) async => const WardrobeCapacity(used: 3, isPro: false, visibleTotal: 3),
        ),
      ],
      child: const MaterialApp(home: WardrobeScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Grow your wardrobe'), findsOneWidget);
    expect(find.text('Enable wardrobe mode'), findsNothing);
    expect(find.text('2/5'), findsOneWidget); // tops row
    expect(find.text('1/4'), findsOneWidget); // bottoms row
    // Already in wardrobe mode: nothing to switch.
    expect(find.text('Add more items'), findsNothing);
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
