/// Mirrors the backend `WardrobeItemResponse` / `WardrobeListResponse`
/// (`app/schemas/wardrobe.py`). Categorical fields are backend Literals carried
/// as plain strings; nullable everywhere the schema is.
library;

import '../../../shared/config/api_config.dart';

class WardrobeItem {
  const WardrobeItem({
    required this.id,
    required this.name,
    required this.category,
    required this.wornCount,
    required this.isFavorite,
    required this.isStarterWardrobe,
    required this.addedVia,
    required this.createdAt,
    required this.updatedAt,
    this.subcategory,
    this.images,
    this.primaryImageUrl,
    this.colorHex,
    this.colorName,
    this.pattern,
    this.material,
    this.formality,
    this.season,
    this.brand,
    this.purchasePrice,
    this.purchaseDate,
    this.description,
    this.lastWorn,
    this.costPerWear,
    this.favoritedAt,
    this.productUrl,
    this.aiDetectionConfidence,
    this.imagesPending = false,
    this.mannequinImages = const [],
  });

  final String id;
  final String name;
  final String category; // tops | bottoms | dresses | shoes | outerwear | accessories | bags | jewelry
  final String? subcategory;
  final List<String>? images;
  final String? primaryImageUrl;
  final String? colorHex;
  final String? colorName;
  final String? pattern;
  final String? material;
  final String? formality;
  final List<String>? season;
  final String? brand;
  final double? purchasePrice;
  final DateTime? purchaseDate;
  final String? description;
  final int wornCount;
  final DateTime? lastWorn;
  final double? costPerWear;
  final bool isFavorite;
  final DateTime? favoritedAt;
  final bool isStarterWardrobe;
  /// Starter items are AWIN products: the buy link for the "Buy" pill.
  final String? productUrl;
  final String addedVia; // manual | scan | batch_upload | starter_seed
  final int? aiDetectionConfidence;

  /// A mannequin shot or the cut-out is still being made on the server: the
  /// app reads the item again shortly to pick them up.
  final bool imagesPending;

  /// Which of [images] are ghost-mannequin shots (transparent, shown on a
  /// background); the rest are the user's photos.
  final List<String> mannequinImages;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Folds an action result (favorite toggle / log-worn) back into the item
  /// without a refetch. [favoritedAt] uses a sentinel so it can be set back to
  /// null on unfavorite; [lastWorn] / [costPerWear] only move forward.
  WardrobeItem copyWith({
    bool? isFavorite,
    Object? favoritedAt = _undefined,
    int? wornCount,
    DateTime? lastWorn,
    double? costPerWear,
  }) {
    return WardrobeItem(
      id: id,
      name: name,
      category: category,
      subcategory: subcategory,
      images: images,
      primaryImageUrl: primaryImageUrl,
      colorHex: colorHex,
      colorName: colorName,
      pattern: pattern,
      material: material,
      formality: formality,
      season: season,
      brand: brand,
      purchasePrice: purchasePrice,
      purchaseDate: purchaseDate,
      description: description,
      wornCount: wornCount ?? this.wornCount,
      lastWorn: lastWorn ?? this.lastWorn,
      costPerWear: costPerWear ?? this.costPerWear,
      isFavorite: isFavorite ?? this.isFavorite,
      favoritedAt: identical(favoritedAt, _undefined)
          ? this.favoritedAt
          : favoritedAt as DateTime?,
      isStarterWardrobe: isStarterWardrobe,
      productUrl: productUrl,
      addedVia: addedVia,
      aiDetectionConfidence: aiDetectionConfidence,
      imagesPending: imagesPending,
      mannequinImages: mannequinImages,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  /// First usable image for the card/hero (primary, else the first uploaded).
  String? get displayImageUrl {
    if (primaryImageUrl != null && primaryImageUrl!.isNotEmpty) {
      return primaryImageUrl;
    }
    final imgs = images;
    if (imgs != null && imgs.isNotEmpty) return imgs.first;
    return null;
  }

  /// The picture shown is a mannequin shot (laid on a background, whole);
  /// otherwise it's the user's photo, shown as it is.
  bool get showsMannequinShot {
    final url = displayImageUrl;
    return url != null && mannequinImages.contains(url);
  }

  /// The mannequin shot is still on its way: the photo is shown meanwhile,
  /// with a loading indicator over it.
  bool get awaitingMannequinShot => imagesPending && !showsMannequinShot;

  /// `outerwear` → "Outerwear".
  String get categoryLabel => _titleCase(category);

  /// "March 2024" from [createdAt] (local).
  String get addedLabel {
    final d = createdAt.toLocal();
    return '${_months[d.month - 1]} ${d.year}';
  }

  /// Relative "Last worn" label, or null if never worn.
  String? get lastWornLabel {
    final worn = lastWorn?.toLocal();
    if (worn == null) return null;
    final today = DateTime.now();
    final days =
        DateTime(today.year, today.month, today.day).difference(
              DateTime(worn.year, worn.month, worn.day),
            ).inDays;
    if (days <= 0) return 'Today';
    if (days == 1) return 'Yesterday';
    if (days < 7) return '$days days ago';
    if (days < 30) return '${(days / 7).floor()} weeks ago';
    return '${_months[worn.month - 1]} ${worn.day}';
  }

  static const _undefined = Object();

  static DateTime? _parseDate(Object? v) =>
      v == null ? null : DateTime.parse(v as String);

  factory WardrobeItem.fromJson(Map<String, dynamic> json) {
    return WardrobeItem(
      id: json['id'] as String,
      name: json['name'] as String,
      category: json['category'] as String,
      subcategory: json['subcategory'] as String?,
      images: (json['images'] as List<dynamic>?)
          ?.map((e) => ApiConfig.resolveImageUrl(e as String)!)
          .toList(),
      primaryImageUrl: ApiConfig.resolveImageUrl(json['primary_image_url'] as String?),
      colorHex: json['color_hex'] as String?,
      colorName: json['color_name'] as String?,
      pattern: json['pattern'] as String?,
      material: json['material'] as String?,
      formality: json['formality'] as String?,
      season: (json['season'] as List<dynamic>?)?.map((e) => e as String).toList(),
      brand: json['brand'] as String?,
      purchasePrice: (json['purchase_price'] as num?)?.toDouble(),
      purchaseDate: _parseDate(json['purchase_date']),
      description: json['description'] as String?,
      wornCount: json['worn_count'] as int? ?? 0,
      lastWorn: _parseDate(json['last_worn']),
      costPerWear: (json['cost_per_wear'] as num?)?.toDouble(),
      isFavorite: json['is_favorite'] as bool? ?? false,
      favoritedAt: _parseDate(json['favorited_at']),
      isStarterWardrobe: json['is_starter_wardrobe'] as bool? ?? false,
      productUrl: json['product_url'] as String?,
      addedVia: json['added_via'] as String? ?? 'manual',
      aiDetectionConfidence: json['ai_detection_confidence'] as int?,
      imagesPending: json['images_pending'] as bool? ?? false,
      mannequinImages: (json['mannequin_images'] as List<dynamic>? ?? const [])
          .map((e) => ApiConfig.resolveImageUrl(e as String)!)
          .toList(),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }
}

extension WardrobeItemJson on WardrobeItem {
  /// The wire shape [WardrobeItem.fromJson] reads — used to keep the grid on
  /// the phone between launches (and to tell whether a refresh changed it).
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'subcategory': subcategory,
    'images': images,
    'primary_image_url': primaryImageUrl,
    'color_hex': colorHex,
    'color_name': colorName,
    'pattern': pattern,
    'material': material,
    'formality': formality,
    'season': season,
    'brand': brand,
    'purchase_price': purchasePrice,
    'purchase_date': purchaseDate?.toIso8601String(),
    'description': description,
    'worn_count': wornCount,
    'last_worn': lastWorn?.toIso8601String(),
    'cost_per_wear': costPerWear,
    'is_favorite': isFavorite,
    'favorited_at': favoritedAt?.toIso8601String(),
    'is_starter_wardrobe': isStarterWardrobe,
    'product_url': productUrl,
    'added_via': addedVia,
    'ai_detection_confidence': aiDetectionConfidence,
    'images_pending': imagesPending,
    'mannequin_images': mannequinImages,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}

class WardrobeListResult {
  const WardrobeListResult({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
  });

  final List<WardrobeItem> items;
  final int total;
  final int limit;
  final int offset;

  factory WardrobeListResult.fromJson(Map<String, dynamic> json) {
    return WardrobeListResult(
      items: (json['items'] as List<dynamic>? ?? const [])
          .map((e) => WardrobeItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      total: json['total'] as int? ?? 0,
      limit: json['limit'] as int? ?? 0,
      offset: json['offset'] as int? ?? 0,
    );
  }
}

/// The category filter chips. `all` sends no `category` param; the rest map to
/// the backend `Category` literal in [query].
enum WardrobeCategoryFilter {
  all(null, 'All Pieces'),
  tops('tops', 'Tops'),
  bottoms('bottoms', 'Bottoms'),
  dresses('dresses', 'Dresses'),
  outerwear('outerwear', 'Outerwear'),
  shoes('shoes', 'Shoes'),
  accessories('accessories', 'Accessories'),
  bags('bags', 'Bags'),
  jewelry('jewelry', 'Jewelry');

  const WardrobeCategoryFilter(this.query, this.label);

  final String? query;
  final String label;
}

String _titleCase(String s) => s
    .split('_')
    .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
