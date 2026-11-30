/// The Shop tab's data (`GET /shop/browse`) and its filters — backend
/// `ShopBrowseResponse` / `shop_browse_service.Filters`.
library;

class BrowseProduct {
  const BrowseProduct({
    required this.id,
    required this.name,
    required this.brand,
    required this.category,
    required this.priceCents,
    required this.currency,
    required this.imageUrl,
    required this.productUrl,
    required this.retailer,
    this.colorName,
    this.sizes = const [],
    this.originalPriceCents,
    this.match,
    this.reason,
    this.wishlisted = false,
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
  final String? colorName;
  final List<String> sizes;

  /// The price before a sale; null when it isn't on sale.
  final int? originalPriceCents;

  /// 0–100, how well it suits the user (null with personalization off).
  final int? match;

  /// Fills a gap | Pairs with N | Staple | In your palette.
  final String? reason;
  final bool wishlisted;

  bool get onSale => (originalPriceCents ?? 0) > priceCents;

  int get discountPercent =>
      onSale ? ((1 - priceCents / originalPriceCents!) * 100).round() : 0;

  /// The card title: the name without the feed's " | colour | size" tail,
  /// and without a leading brand or "Women's"/"Men's" (the brand line above
  /// already says it): "boohoo Women's Belted Coat | black" → "Belted Coat".
  String get shortName {
    var n = name.split('|').first.trim();
    final b = brand.trim();
    if (b.isNotEmpty && n.toLowerCase().startsWith('${b.toLowerCase()} ')) {
      n = n.substring(b.length).trim();
    }
    n = n.replaceFirst(
      RegExp(r"^(women['’]?s|men['’]?s)\s+", caseSensitive: false),
      '',
    );
    return n.isEmpty ? name.split('|').first.trim() : n;
  }

  BrowseProduct copyWith({bool? wishlisted}) => BrowseProduct(
    id: id,
    name: name,
    brand: brand,
    category: category,
    priceCents: priceCents,
    currency: currency,
    imageUrl: imageUrl,
    productUrl: productUrl,
    retailer: retailer,
    colorName: colorName,
    sizes: sizes,
    originalPriceCents: originalPriceCents,
    match: match,
    reason: reason,
    wishlisted: wishlisted ?? this.wishlisted,
  );

  factory BrowseProduct.fromJson(Map<String, dynamic> j) => BrowseProduct(
    id: j['id'] as String,
    name: j['name'] as String,
    brand: j['brand'] as String? ?? '',
    category: j['category'] as String? ?? '',
    priceCents: j['price_cents'] as int,
    currency: j['currency'] as String? ?? 'USD',
    imageUrl: j['image_url'] as String? ?? '',
    productUrl: j['product_url'] as String? ?? '',
    retailer: j['retailer'] as String? ?? '',
    colorName: j['color_name'] as String?,
    sizes: (j['sizes'] as List? ?? const []).cast<String>(),
    originalPriceCents: j['original_price_cents'] as int?,
    match: j['match'] as int?,
    reason: j['reason'] as String?,
    wishlisted: j['wishlisted'] as bool? ?? false,
  );
}

class BrowseGap {
  const BrowseGap({
    required this.category,
    required this.phrase,
    required this.pairsWith,
  });

  final String category;
  final String phrase;
  final int pairsWith;

  factory BrowseGap.fromJson(Map<String, dynamic> j) => BrowseGap(
    category: j['category'] as String,
    phrase: j['phrase'] as String,
    pairsWith: j['pairs_with'] as int? ?? 0,
  );
}

class ShopBrowse {
  const ShopBrowse({
    required this.results,
    required this.total,
    required this.filtersActive,
    this.gap,
    this.forYou = const [],
    this.deals = const [],
    this.popular = const [],
    this.colourFacets = const [],
    this.mySizes = const {},
    this.saleAvailable = true,
  });

  final List<BrowseProduct> results;
  final int total;
  final int filtersActive;
  final BrowseGap? gap;
  final List<BrowseProduct> forYou;
  final List<BrowseProduct> deals;
  final List<BrowseProduct> popular;
  final List<String> colourFacets;
  final Map<String, String> mySizes;

  /// Anything in the shop is marked down right now.
  final bool saleAvailable;

  bool get hasMore => results.length < total;

  static List<BrowseProduct> _list(Object? v) => [
    for (final p in (v as List? ?? const []))
      BrowseProduct.fromJson((p as Map).cast<String, dynamic>()),
  ];

  factory ShopBrowse.fromJson(Map<String, dynamic> j) => ShopBrowse(
    results: _list(j['results']),
    total: j['total'] as int? ?? 0,
    filtersActive: j['filters_active'] as int? ?? 0,
    gap: j['gap'] == null
        ? null
        : BrowseGap.fromJson((j['gap'] as Map).cast<String, dynamic>()),
    forYou: _list(j['for_you']),
    deals: _list(j['deals']),
    popular: _list(j['popular']),
    colourFacets: (j['colour_facets'] as List? ?? const []).cast<String>(),
    mySizes: ((j['my_sizes'] as Map?) ?? const {}).cast<String, String>(),
    saleAvailable: j['sale_available'] as bool? ?? true,
  );

  ShopBrowse copyWith({
    List<BrowseProduct>? results,
    List<BrowseProduct>? forYou,
    List<BrowseProduct>? deals,
    List<BrowseProduct>? popular,
  }) => ShopBrowse(
    results: results ?? this.results,
    total: total,
    filtersActive: filtersActive,
    gap: gap,
    forYou: forYou ?? this.forYou,
    deals: deals ?? this.deals,
    popular: popular ?? this.popular,
    colourFacets: colourFacets,
    mySizes: mySizes,
    saleAvailable: saleAvailable,
  );
}

/// What the filter sheet sets. Prices in dollars (the slider's unit).
class ShopFilters {
  const ShopFilters({
    this.categories = const {},
    this.colours = const {},
    this.priceMin,
    this.priceMax,
    this.occasions = const {},
    this.sizes = const {},
    this.mySizes = false,
    this.onSale = false,
    this.query = '',
    this.sort = 'best_match',
  });

  static const priceCeiling = 500.0;

  final Set<String> categories;
  final Set<String> colours;
  final double? priceMin;
  final double? priceMax;
  final Set<String> occasions;
  final Set<String> sizes;
  final bool mySizes;
  final bool onSale;
  final String query;
  final String sort;

  /// How many filters are set — the Filters chip's badge (sort and search
  /// aren't filters).
  int get activeCount => [
    categories.isNotEmpty,
    colours.isNotEmpty,
    priceMin != null || priceMax != null,
    occasions.isNotEmpty,
    sizes.isNotEmpty || mySizes,
    onSale,
  ].where((b) => b).length;

  bool get isEmpty => activeCount == 0 && query.isEmpty;

  ShopFilters copyWith({
    Set<String>? categories,
    Set<String>? colours,
    double? Function()? priceMin,
    double? Function()? priceMax,
    Set<String>? occasions,
    Set<String>? sizes,
    bool? mySizes,
    bool? onSale,
    String? query,
    String? sort,
  }) => ShopFilters(
    categories: categories ?? this.categories,
    colours: colours ?? this.colours,
    priceMin: priceMin != null ? priceMin() : this.priceMin,
    priceMax: priceMax != null ? priceMax() : this.priceMax,
    occasions: occasions ?? this.occasions,
    sizes: sizes ?? this.sizes,
    mySizes: mySizes ?? this.mySizes,
    onSale: onSale ?? this.onSale,
    query: query ?? this.query,
    sort: sort ?? this.sort,
  );

  /// Filters cleared, search and sort kept.
  ShopFilters cleared() => ShopFilters(query: query, sort: sort);

  Map<String, dynamic> toQuery() => {
    if (categories.isNotEmpty) 'category': categories.toList(),
    if (colours.isNotEmpty) 'colour': colours.toList(),
    'price_min': ?priceMin,
    'price_max': ?priceMax,
    if (occasions.isNotEmpty) 'occasion': occasions.toList(),
    if (sizes.isNotEmpty) 'size': sizes.toList(),
    if (mySizes) 'my_sizes': true,
    if (onSale) 'on_sale': true,
    if (query.trim().isNotEmpty) 'q': query.trim(),
    if (sort != 'best_match') 'sort': sort,
  };

  @override
  bool operator ==(Object other) =>
      other is ShopFilters &&
      other.toQuery().toString() == toQuery().toString();

  @override
  int get hashCode => toQuery().toString().hashCode;
}
