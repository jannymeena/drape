import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/today/models/outfit_reasoning.dart';
import 'package:mobile/modules/today/today_service.dart';
import 'package:mobile/modules/today/widgets/outfit_card.dart';
import 'package:mobile/modules/today/widgets/outfit_collage.dart';
import 'package:mobile/modules/today/widgets/outfit_garment_grid.dart';
import 'package:mobile/modules/today/widgets/outfit_reasoning_sheet.dart';

/// Tapping a wardrobe-mode look's picture lists its pieces, item by item.
/// The card's picture: the flat-lay, or the photo collage.
final _picture = find.byWidgetPredicate(
  (w) => w is OutfitGarmentGrid || w is OutfitCollage,
);

void main() {
  const reasoning = OutfitReasoning(
    outfitId: 'o1',
    items: [
      ReasoningItem(
        itemId: 'a',
        name: 'Navy blazer',
        whyItWorks: 'Sharpens the denim.',
        category: 'outerwear',
      ),
      ReasoningItem(
        itemId: 'b',
        name: 'White tee',
        whyItWorks: 'A clean base.',
        category: 'tops',
      ),
    ],
    compatibilityLabel: 'High compatibility',
    factors: [],
    fullText: 'Stubbed reasoning.',
    compatibilityScore: 90,
  );

  Widget host({required bool shopTheLook}) => ProviderScope(
    overrides: [
      outfitReasoningProvider.overrideWith((ref, id) async => reasoning),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Builder(
            builder: (context) => OutfitCard(
              outfit: OutfitCardData(
                id: 'o1',
                occasion: 'Casual',
                reasoning: 'Easy and sharp.',
                shopTheLook: shopTheLook,
                items: const [
                  GarmentCell(name: 'Navy blazer', category: 'outerwear'),
                  GarmentCell(name: 'White tee', category: 'tops'),
                ],
              ),
              onPieces: () => showOutfitPiecesSheet(context, 'o1'),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('tapping the picture lists the pieces with their why', (
    tester,
  ) async {
    await tester.pumpWidget(host(shopTheLook: false));
    await tester.tap(_picture);
    await tester.pumpAndSettle();

    expect(find.text('Item by item'), findsOneWidget);
    expect(find.byType(ReasoningItemRow), findsNWidgets(2));
    expect(find.text('Sharpens the denim.'), findsOneWidget);
    expect(find.text('A clean base.'), findsOneWidget);
    // Just the pieces: no narrative or score.
    expect(find.text('Stubbed reasoning.'), findsNothing);
    expect(find.text('Compatibility Score'), findsNothing);
  });

  testWidgets('a starter (shop) look keeps its picture for Buy links', (
    tester,
  ) async {
    await tester.pumpWidget(host(shopTheLook: true));
    await tester.tap(_picture);
    await tester.pumpAndSettle();
    expect(find.text('Item by item'), findsNothing);
  });
}
