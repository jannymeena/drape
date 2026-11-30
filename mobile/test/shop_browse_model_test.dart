import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/shop/models/browse.dart';

BrowseProduct _p({
  String name = 'boohoo Women\'s Belted Coat | black | Size 10',
  int price = 3120,
  int? was,
}) => BrowseProduct(
  id: '1',
  name: name,
  brand: 'boohoo',
  category: 'outerwear',
  priceCents: price,
  currency: 'USD',
  imageUrl: '',
  productUrl: '',
  retailer: 'boohoo',
  originalPriceCents: was,
);

void main() {
  test('card titles drop the brand, gender and feed tail', () {
    expect(_p().shortName, 'Belted Coat');
    expect(_p(name: 'Linen Overcoat').shortName, 'Linen Overcoat');
  });

  test('sale maths', () {
    expect(_p(price: 9800, was: 14000).discountPercent, 30);
    expect(_p(price: 9800).onSale, isFalse);
  });

  test('filters count what is set and become query params', () {
    const none = ShopFilters();
    expect(none.activeCount, 0);
    expect(none.toQuery(), isEmpty);
    final f = none.copyWith(
      categories: {'tops'},
      colours: {'black', 'navy'},
      priceMax: () => 250,
      mySizes: true,
      query: 'blazer',
      sort: 'price_asc',
    );
    expect(
      f.activeCount,
      4,
    ); // category, colour, price, size — not search or sort
    expect(f.toQuery(), {
      'category': ['tops'],
      'colour': ['black', 'navy'],
      'price_max': 250,
      'my_sizes': true,
      'q': 'blazer',
      'sort': 'price_asc',
    });
    expect(f.cleared(), const ShopFilters(query: 'blazer', sort: 'price_asc'));
  });
}
