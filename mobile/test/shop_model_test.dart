import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/shop/models/shop.dart';

void main() {
  test('WishlistEntry surfaces price drops', () {
    final entry = WishlistEntry.fromJson({
      'product': {
        'id': 'p1',
        'name': 'Camel Overcoat',
        'brand': 'COS',
        'category': 'outerwear',
        'price_cents': 29000,
        'currency': 'CAD',
        'image_url': '',
        'product_url': '',
        'retailer': 'COS',
      },
      'added_price_cents': 29000,
      'current_price_cents': 23200,
      'price_drop_cents': 5800,
      'added_at': '2026-07-05T00:00:00Z',
    });
    expect(entry.hasDrop, isTrue);
    expect(entry.priceDropCents, 5800);
  });
}
