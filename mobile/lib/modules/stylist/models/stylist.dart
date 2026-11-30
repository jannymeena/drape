/// The Stylist tab's data — backend `/stylist/*` (`app/schemas/stylist.py`).
library;

import 'dart:convert';

import '../../today/models/outfit.dart' show WeatherContext;
import '../../today/models/today_dashboard.dart' show WeatherAttribution;
import '../../today/models/usage.dart';

export '../../today/models/usage.dart' show UsageCounters;

// ─── Home ────────────────────────────────────────────────────────────────────

class StylistPrompt {
  const StylistPrompt({required this.kind, required this.text});

  final String kind; // occasion | outfits | gaps | buy
  final String text;

  factory StylistPrompt.fromJson(Map<String, dynamic> j) =>
      StylistPrompt(kind: j['kind'] as String, text: j['text'] as String);
}

class StylistTip {
  const StylistTip({required this.title, required this.body});

  final String title;
  final String body;

  factory StylistTip.fromJson(Map<String, dynamic> j) =>
      StylistTip(title: j['title'] as String, body: j['body'] as String);
}

class StylistHome {
  const StylistHome({
    required this.firstName,
    required this.wardrobeCount,
    required this.hasMeasurements,
    required this.palette,
    required this.prompts,
    required this.tip,
    required this.chats,
    required this.buyChecks,
    required this.isPro,
    this.signature = '',
  });

  /// The JSON it was read from — two homes with the same signature show
  /// the same page (a background refresh then leaves the screen alone).
  final String signature;

  final String? firstName;
  final int wardrobeCount;
  final bool hasMeasurements;
  final String? palette;
  final List<StylistPrompt> prompts;
  final StylistTip tip;
  final UsageCounters chats;
  final UsageCounters buyChecks;
  final bool isPro;

  factory StylistHome.fromJson(Map<String, dynamic> j) => StylistHome(
    firstName: j['first_name'] as String?,
    wardrobeCount: j['wardrobe_count'] as int? ?? 0,
    hasMeasurements: j['has_measurements'] as bool? ?? false,
    palette: j['palette'] as String?,
    prompts: [
      for (final p in (j['prompts'] as List? ?? const []))
        StylistPrompt.fromJson((p as Map).cast<String, dynamic>()),
    ],
    tip: StylistTip.fromJson((j['tip'] as Map).cast<String, dynamic>()),
    chats: UsageCounters.fromJson((j['chats'] as Map).cast<String, dynamic>()),
    buyChecks: UsageCounters.fromJson(
      (j['buy_checks'] as Map).cast<String, dynamic>(),
    ),
    isPro: j['is_pro'] as bool? ?? false,
    signature: jsonEncode(j),
  );
}

/// "2 of 25 chats left this week" / "3 free this week"; null for Pro.
String? allowanceLeft(
  UsageCounters c, {
  required String noun,
  bool isPro = false,
}) {
  if (isPro || c.limit >= 1000000) return null;
  return '${c.remaining} of ${c.limit} $noun left this week';
}

// ─── Chat ────────────────────────────────────────────────────────────────────

class ChatOutfitItem {
  const ChatOutfitItem({
    required this.itemId,
    required this.name,
    required this.category,
    this.subcategory,
    this.imageUrl,
  });

  final String itemId;
  final String name;
  final String category;
  final String? subcategory;
  final String? imageUrl;

  /// The tile label: "COAT", "KNIT", "BOOTS".
  String get label {
    final raw = (subcategory?.isNotEmpty ?? false) ? subcategory! : category;
    return raw.replaceAll('_', ' ').toUpperCase();
  }

  factory ChatOutfitItem.fromJson(Map<String, dynamic> j) => ChatOutfitItem(
    itemId: j['item_id'] as String,
    name: j['name'] as String? ?? '',
    category: j['category'] as String? ?? '',
    subcategory: j['subcategory'] as String?,
    imageUrl: j['image_url'] as String?,
  );
}

/// An outfit from the user's own wardrobe in a stylist answer.
class ChatOutfit {
  const ChatOutfit({
    required this.name,
    required this.items,
    this.tag,
    this.note = '',
    this.outfitId,
    this.saved = false,
    this.worn = false,
  });

  final String name;
  final String? tag; // "Dinner casual"
  final String note;
  final List<ChatOutfitItem> items;
  final String? outfitId;
  final bool saved;
  final bool worn;

  ChatOutfit copyWith({String? outfitId, bool? saved, bool? worn}) =>
      ChatOutfit(
        name: name,
        tag: tag,
        note: note,
        items: items,
        outfitId: outfitId ?? this.outfitId,
        saved: saved ?? this.saved,
        worn: worn ?? this.worn,
      );

  factory ChatOutfit.fromJson(Map<String, dynamic> j) => ChatOutfit(
    name: j['name'] as String? ?? '',
    tag: j['tag'] as String?,
    note: j['note'] as String? ?? '',
    items: [
      for (final i in (j['items'] as List? ?? const []))
        ChatOutfitItem.fromJson((i as Map).cast<String, dynamic>()),
    ],
    outfitId: j['outfit_id'] as String?,
    saved: j['saved'] as bool? ?? false,
    worn: j['worn'] as bool? ?? false,
  );
}

class AdvisorLookItem {
  const AdvisorLookItem({
    required this.productId,
    required this.name,
    required this.brand,
    required this.category,
    required this.priceCents,
    required this.currency,
    required this.imageUrl,
    required this.productUrl,
    required this.retailer,
  });

  final String productId;
  final String name;
  final String brand;
  final String category;
  final int priceCents;
  final String currency;
  final String imageUrl;
  final String productUrl;
  final String retailer;

  String get priceLabel => '\$${(priceCents / 100).toStringAsFixed(0)}';

  /// The name without the feed's " | colour" tail, a leading brand or
  /// "Women's"/"Men's" (the brand shows beside it).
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
    return n.isEmpty ? name : n;
  }

  factory AdvisorLookItem.fromJson(Map<String, dynamic> json) =>
      AdvisorLookItem(
        productId: json['product_id'] as String,
        name: json['name'] as String,
        brand: json['brand'] as String? ?? '',
        category: json['category'] as String? ?? '',
        priceCents: json['price_cents'] as int,
        currency: json['currency'] as String? ?? 'CAD',
        imageUrl: json['image_url'] as String? ?? '',
        productUrl: json['product_url'] as String? ?? '',
        retailer: json['retailer'] as String? ?? '',
      );
}

/// Pieces to buy in a stylist answer.
class AdvisorLook {
  const AdvisorLook({
    required this.name,
    required this.note,
    required this.items,
    required this.totalPriceCents,
  });

  final String name;
  final String note;
  final List<AdvisorLookItem> items;
  final int totalPriceCents;

  String get totalLabel => '~\$${(totalPriceCents / 100).toStringAsFixed(0)}';

  factory AdvisorLook.fromJson(Map<String, dynamic> json) => AdvisorLook(
    name: json['name'] as String? ?? '',
    note: json['note'] as String? ?? '',
    items: (json['items'] as List<dynamic>? ?? const [])
        .map((e) => AdvisorLookItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    totalPriceCents: json['total_price_cents'] as int? ?? 0,
  );
}

class ChatMessage {
  const ChatMessage({
    required this.role,
    required this.content,
    this.photo = false,
    this.outfits = const [],
    this.looks = const [],
    this.followUps = const [],
    this.weather,
    this.feedback,
  });

  final String role; // user | assistant
  final String content;
  final bool photo;
  final List<ChatOutfit> outfits;
  final List<AdvisorLook> looks;
  final List<String> followUps;
  final WeatherContext? weather;
  final String? feedback; // up | down

  bool get isUser => role == 'user';

  ChatMessage copyWith({
    List<ChatOutfit>? outfits,
    String? Function()? feedback,
  }) => ChatMessage(
    role: role,
    content: content,
    photo: photo,
    outfits: outfits ?? this.outfits,
    looks: looks,
    followUps: followUps,
    weather: weather,
    feedback: feedback != null ? feedback() : this.feedback,
  );

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    role: j['role'] as String,
    content: j['content'] as String? ?? '',
    photo: j['photo'] as bool? ?? false,
    outfits: [
      for (final o in (j['outfits'] as List? ?? const []))
        ChatOutfit.fromJson((o as Map).cast<String, dynamic>()),
    ],
    looks: [
      for (final l in (j['looks'] as List? ?? const []))
        AdvisorLook.fromJson((l as Map).cast<String, dynamic>()),
    ],
    followUps: (j['follow_ups'] as List? ?? const []).cast<String>(),
    weather: j['weather'] == null
        ? null
        : WeatherContext.fromJson(
            (j['weather'] as Map).cast<String, dynamic>(),
          ),
    feedback: j['feedback'] as String?,
  );
}

class ChatConversation {
  const ChatConversation({
    required this.id,
    required this.title,
    required this.messages,
    required this.updatedAt,
    this.usage,
    this.weatherAttribution,
  });

  final String id;
  final String title;
  final List<ChatMessage> messages;
  final DateTime updatedAt;
  final UsageCounters? usage;
  final WeatherAttribution? weatherAttribution;

  /// Chats this conversation used from the weekly allowance: one per
  /// answered question (a failed turn uses nothing and leaves no reply).
  int get chatsUsed => messages.where((m) => m.role == 'assistant').length;

  factory ChatConversation.fromJson(Map<String, dynamic> j) => ChatConversation(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    messages: [
      for (final m in (j['messages'] as List? ?? const []))
        ChatMessage.fromJson((m as Map).cast<String, dynamic>()),
    ],
    updatedAt: DateTime.parse(j['updated_at'] as String),
    usage: j['usage'] == null
        ? null
        : UsageCounters.fromJson((j['usage'] as Map).cast<String, dynamic>()),
    weatherAttribution: j['weather_attribution'] == null
        ? null
        : WeatherAttribution.fromJson(
            (j['weather_attribution'] as Map).cast<String, dynamic>(),
          ),
  );
}

// ─── Buy or Skip ─────────────────────────────────────────────────────────────

class BuyCheck {
  const BuyCheck({
    required this.id,
    required this.verdict,
    required this.score,
    required this.fitReason,
    required this.valueReason,
    required this.gapReason,
    required this.createdAt,
    this.productName,
    this.source = 'photo',
    this.sourceUrl,
    this.imageUrl,
    this.priceCents,
    this.currency,
    this.retailer,
  });

  final String id;
  final String verdict; // buy | dont_buy
  final int score;
  final String fitReason;
  final String valueReason;
  final String gapReason;
  final DateTime createdAt;
  final String? productName;
  final String source; // photo | link
  final String? sourceUrl;
  final String? imageUrl;
  final int? priceCents;
  final String? currency;
  final String? retailer;

  bool get isBuy => verdict == 'buy';

  /// The shortest reason — the Recent checks line.
  String get summary => [
    gapReason,
    fitReason,
    valueReason,
  ].firstWhere((r) => r.trim().isNotEmpty, orElse: () => '');

  factory BuyCheck.fromJson(Map<String, dynamic> j) => BuyCheck(
    id: j['id'] as String,
    verdict: j['verdict'] as String,
    score: j['score'] as int,
    fitReason: j['fit_reason'] as String? ?? '',
    valueReason: j['value_reason'] as String? ?? '',
    gapReason: j['gap_reason'] as String? ?? '',
    createdAt: DateTime.parse(j['created_at'] as String),
    productName: j['product_name'] as String?,
    source: j['source'] as String? ?? 'photo',
    sourceUrl: j['source_url'] as String?,
    imageUrl: j['image_url'] as String?,
    priceCents: j['price_cents'] as int?,
    currency: j['currency'] as String?,
    retailer: j['retailer'] as String?,
  );
}

class BuyCheckHistory {
  const BuyCheckHistory({required this.checks, this.usage});

  final List<BuyCheck> checks;
  final UsageCounters? usage;

  factory BuyCheckHistory.fromJson(Map<String, dynamic> j) => BuyCheckHistory(
    checks: [
      for (final c in (j['checks'] as List? ?? const []))
        BuyCheck.fromJson((c as Map).cast<String, dynamic>()),
    ],
    usage: j['usage'] == null
        ? null
        : UsageCounters.fromJson((j['usage'] as Map).cast<String, dynamic>()),
  );
}

// ─── Gap Analyzer ────────────────────────────────────────────────────────────

class AnalyzerGap {
  const AnalyzerGap({
    required this.category,
    required this.label,
    required this.title,
    required this.reason,
    required this.priority,
    required this.have,
    required this.recommended,
    required this.outfitsUnlocked,
    this.imageUrl,
  });

  final String category;
  final String label;
  final String title;
  final String reason;
  final String priority; // high | medium
  final int have;
  final int recommended;
  final int outfitsUnlocked;
  final String? imageUrl;

  factory AnalyzerGap.fromJson(Map<String, dynamic> j) => AnalyzerGap(
    category: j['category'] as String,
    label: j['label'] as String? ?? '',
    title: j['title'] as String? ?? '',
    reason: j['reason'] as String? ?? '',
    priority: j['priority'] as String? ?? 'medium',
    have: j['have'] as int? ?? 0,
    recommended: j['recommended'] as int? ?? 0,
    outfitsUnlocked: j['outfits_unlocked'] as int? ?? 0,
    imageUrl: j['image_url'] as String?,
  );
}

class GapSample {
  const GapSample({required this.label, this.imageUrl});

  final String label;
  final String? imageUrl;

  factory GapSample.fromJson(Map<String, dynamic> j) => GapSample(
    label: j['label'] as String,
    imageUrl: j['image_url'] as String?,
  );
}

class GapAnalyzer {
  const GapAnalyzer({
    required this.ready,
    required this.itemCount,
    required this.minItems,
    this.neededHint,
    this.samples = const [],
    this.score,
    this.scoreAfter,
    this.keyPieces = 0,
    this.gaps = const [],
    this.hiddenGaps = 0,
    this.plenty = const [],
  });

  final bool ready;
  final int itemCount;
  final int minItems;
  final String? neededHint;
  final List<GapSample> samples;
  final int? score;
  final int? scoreAfter;
  final int keyPieces;
  final List<AnalyzerGap> gaps;
  final int hiddenGaps;
  final List<(String, int)> plenty;

  factory GapAnalyzer.fromJson(Map<String, dynamic> j) => GapAnalyzer(
    ready: j['ready'] as bool? ?? false,
    itemCount: j['item_count'] as int? ?? 0,
    minItems: j['min_items'] as int? ?? 10,
    neededHint: j['needed_hint'] as String?,
    samples: [
      for (final s in (j['samples'] as List? ?? const []))
        GapSample.fromJson((s as Map).cast<String, dynamic>()),
    ],
    score: j['score'] as int?,
    scoreAfter: j['score_after'] as int?,
    keyPieces: j['key_pieces'] as int? ?? 0,
    gaps: [
      for (final g in (j['gaps'] as List? ?? const []))
        AnalyzerGap.fromJson((g as Map).cast<String, dynamic>()),
    ],
    hiddenGaps: j['hidden_gaps'] as int? ?? 0,
    plenty: [
      for (final p in (j['plenty'] as List? ?? const []))
        ((p as Map)['label'] as String, p['count'] as int),
    ],
  );
}
