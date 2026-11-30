import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_item.dart';
import 'package:mobile/modules/wardrobe/screens/item_detail_screen.dart';
import 'package:mobile/modules/wardrobe/wardrobe_service.dart';

WardrobeItem _item({required bool starter, bool favorite = false}) =>
    WardrobeItem(
      id: 'i1',
      name: 'Camel Wool Coat',
      category: 'outerwear',
      wornCount: 3,
      isFavorite: favorite,
      isStarterWardrobe: starter,
      addedVia: starter ? 'starter_seed' : 'manual',
      purchasePrice: 120,
      costPerWear: 40,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    );

Future<void> _pump(WidgetTester tester, WardrobeItem item) async {
  tester.view.physicalSize = const Size(390, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [wardrobeItemProvider('i1').overrideWith((ref) async => item)],
      child: const MaterialApp(home: ItemDetailScreen(itemId: 'i1')),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('my item: edit + heart on the photo, wear details, both actions '
      'in the page', (tester) async {
    await _pump(tester, _item(starter: false));

    // No ⋮ menu; edit bottom-left and the heart bottom-right on the photo.
    expect(find.byIcon(Icons.more_vert), findsNothing);
    final edit = tester.getCenter(find.byTooltip('Edit'));
    final heart = tester.getCenter(find.byTooltip('Add to favorites'));
    expect(edit.dx, lessThan(heart.dx));
    expect(edit.dy, heart.dy);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.text('STARTER'), findsNothing);

    expect(find.text('COST PER WEAR'), findsOneWidget);
    expect(find.text('Worn'), findsOneWidget);
    expect(find.text('Last worn'), findsOneWidget);

    // The buttons follow the details, inside the scrolling page.
    expect(find.text('Log as Worn Today'), findsOneWidget);
    expect(find.text('Remove from Wardrobe'), findsOneWidget);
    final list = find.byType(ListView);
    expect(
      find.descendant(of: list, matching: find.text('Remove from Wardrobe')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.text('Log as Worn Today')).dy,
      greaterThan(tester.getTopLeft(find.text('Last worn')).dy),
    );
  });

  testWidgets('starter piece: marked, not editable, nothing about wearing; '
      'favourite and remove only', (tester) async {
    await _pump(tester, _item(starter: true, favorite: true));

    // STARTER on the left of the photo, the category on the right.
    final starter = tester.getCenter(find.text('STARTER'));
    final category = tester.getCenter(find.text('OUTERWEAR'));
    expect(starter.dx, lessThan(category.dx));

    expect(find.byTooltip('Edit'), findsNothing);
    expect(find.byIcon(Icons.edit), findsNothing);
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.byTooltip('Remove from favorites'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);

    expect(find.text('COST PER WEAR'), findsNothing);
    expect(find.text('Worn'), findsNothing);
    expect(find.text('Last worn'), findsNothing);
    expect(find.text('Log as Worn Today'), findsNothing);
    expect(find.text('Remove from Wardrobe'), findsOneWidget);
  });
}
