/// Wire models for `/shop/*` (items 7a–7e). Mirrors backend `schemas/shop.py`.
library;

class ShopProduct {
  const ShopProduct({
    required this.id,
    required this.name,
    required this.brand,
    required this.category,
    required this.priceCents,
    required this.currency,
    required this.imageUrl,
    required this.productUrl,
    required this.retailer,
  });

  final String id;
  final String name;
  final String brand;
  final String category;
  final int priceCents;
  final String currency;
  final String imageUrl;
  final String productUrl;
  final String retailer;

  String get priceLabel => '\$${(priceCents / 100).toStringAsFixed(2)}';

  factory ShopProduct.fromJson(Map<String, dynamic> json) => ShopProduct(
        id: json['id'] as String,
        name: json['name'] as String,
        brand: json['brand'] as String,
        category: json['category'] as String,
        priceCents: json['price_cents'] as int,
        currency: json['currency'] as String? ?? 'CAD',
        imageUrl: json['image_url'] as String? ?? '',
        productUrl: json['product_url'] as String? ?? '',
        retailer: json['retailer'] as String? ?? '',
      );
}

class ShopFeed {
  const ShopFeed({required this.products, required this.measurementsComplete});

  final List<ShopProduct> products;
  final bool measurementsComplete;

  factory ShopFeed.fromJson(Map<String, dynamic> json) => ShopFeed(
        products: (json['products'] as List<dynamic>)
            .map((e) => ShopProduct.fromJson(e as Map<String, dynamic>))
            .toList(),
        measurementsComplete: json['measurements_complete'] as bool? ?? false,
      );
}

/// A real catalog product inside an advisor look — snapshotted server-side,
/// so it carries everything the card and the Buy link need.
class WishlistEntry {
  const WishlistEntry({
    required this.product,
    required this.addedPriceCents,
    required this.priceDropCents,
    this.currentPriceCents,
  });

  final ShopProduct product;
  final int addedPriceCents;
  final int priceDropCents; // 0 = no drop
  final int? currentPriceCents;

  bool get hasDrop => priceDropCents > 0;

  factory WishlistEntry.fromJson(Map<String, dynamic> json) => WishlistEntry(
        product: ShopProduct.fromJson(json['product'] as Map<String, dynamic>),
        addedPriceCents: json['added_price_cents'] as int,
        priceDropCents: json['price_drop_cents'] as int? ?? 0,
        currentPriceCents: json['current_price_cents'] as int?,
      );
}
