import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/shop/models/shop.dart';
import 'package:mobile/modules/shop/screens/wishlist_screen.dart';
import 'package:mobile/modules/shop/shop_service.dart';
import 'package:mobile/shared/widgets/thumbnail_image.dart';

WishlistEntry _entry(String id, String imageUrl) => WishlistEntry.fromJson({
      'product': {
        'id': id,
        'name': 'Velvet Dress $id',
        'brand': 'boohoo',
        'category': 'dresses',
        'price_cents': 4500,
        'image_url': imageUrl,
        'product_url': '',
      },
      'added_price_cents': 4500,
    });

void main() {
  testWidgets('wishlist cards show the product photo', (tester) async {
    const url = 'https://example.com/dress.jpg';
    await tester.pumpWidget(ProviderScope(
      overrides: [
        wishlistProvider.overrideWith(
          (_) async => [_entry('a', url), _entry('b', '')],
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
  });
}
