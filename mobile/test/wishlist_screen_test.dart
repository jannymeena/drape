import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/shop/models/shop.dart';
import 'package:mobile/modules/shop/screens/wishlist_screen.dart';
import 'package:mobile/modules/shop/shop_service.dart';
import 'package:mobile/shared/widgets/thumbnail_image.dart';

WishlistEntry _entry(String id, String imageUrl, {int drop = 0}) =>
    WishlistEntry.fromJson({
      'product': {
        'id': id,
        'name': "boohoo Women's Velvet Bardot Crepe Dress in Chocolate | "
            'Size: 12 $id',
        'brand': 'boohoo',
        'category': 'dresses',
        'price_cents': 4500,
        'image_url': imageUrl,
        'product_url': 'https://example.com/buy',
      },
      'added_price_cents': 4500,
      'price_drop_cents': drop,
      'current_price_cents': 4500 - drop,
    });

void main() {
  testWidgets('wishlist cards show the product photo', (tester) async {
    const url = 'https://example.com/dress.jpg';
    await tester.pumpWidget(ProviderScope(
      overrides: [
        wishlistProvider.overrideWith(
          (_) async => [_entry('a', url, drop: 500), _entry('b', '')],
        ),
      ],
      child: const MaterialApp(home: WishlistScreen()),
    ));
    await tester.pump();

    // The saved piece's photo, not a placeholder…
    expect(
      find.byWidgetPredicate((w) => w is ThumbnailImage && w.imageUrl == url),
      findsOneWidget,
    );
    // …and the hanger only for a product with no photo.
    expect(find.byType(ThumbnailImage), findsOneWidget);
    expect(find.byIcon(Icons.checkroom_outlined), findsOneWidget);

    // Long names fit beside the photo: each card is the photo (88) plus its
    // padding (2 × 14), no taller — price drop and Buy included.
    final cardHeights = [
      for (final w in tester.widgetList(find.byType(InkWell)))
        tester.renderObject<RenderBox>(find.byWidget(w)).size.height,
    ].where((h) => h > 40); // skip the small Buy pills
    expect(cardHeights, [88 + 28, 88 + 28]);
    expect(find.text('PRICE DROP \$5 CAD'), findsOneWidget);
    expect(find.text('BUY'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // What it really is: the pieces you hearted.
    expect(find.text('SAVED PIECES'), findsOneWidget);
    expect(find.text('CURATED SELECTION'), findsNothing);

    // No share icon, no closing quote.
    expect(find.byIcon(Icons.ios_share), findsNothing);
    expect(find.textContaining('Style is a way'), findsNothing);
    expect(find.textContaining('RACHEL ZOE'), findsNothing);
  });
}
