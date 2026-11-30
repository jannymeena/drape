import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/shop/models/shop.dart';

void main() {
  test('ShopFeed parses products and the measurements gate', () {
    final feed = ShopFeed.fromJson({
      'products': [
        {
          'id': 'p1',
          'name': 'White Linen Shirt',
          'brand': 'Everlane',
          'category': 'tops',
          'price_cents': 6800,
          'currency': 'CAD',
          'image_url': 'https://cdn/x.jpg',
          'product_url': 'https://shop/x',
          'retailer': 'Everlane',
        },
      ],
      'measurements_complete': false,
    });
    expect(feed.products.single.priceLabel, r'$68.00');
    expect(feed.measurementsComplete, isFalse);
  });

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
