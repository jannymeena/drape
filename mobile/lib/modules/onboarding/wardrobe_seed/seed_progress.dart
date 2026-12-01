import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/session_epoch.dart';
import '../../wardrobe/models/wardrobe_item.dart';
import '../../wardrobe/wardrobe_service.dart';

/// The wardrobe seed: the first 14 real items a new user adds after the
/// Style Blueprint (Stitch "Build My Wardrobe" / "Why 14 items?"). The mix is
/// what one outfit needs — a top, a bottom and shoes — sized so the
/// suggestions don't repeat, and is the backend's `REAL_WARDROBE_TARGETS`
/// (what retires the starter wardrobe). Dresses, bags, belts and scarves
/// count toward the 14 but have no target of their own.
class SeedTarget {
  const SeedTarget(this.category, this.label, this.target);

  /// Backend `Category` literal.
  final String category;
  final String label;
  final int target;

  /// "Add 2 more tops" / "Add 1 more top".
  String more(int n) =>
      'Add $n more ${n == 1 ? _singular : label.toLowerCase()}';

  String get _singular => switch (category) {
    'tops' => 'top',
    'bottoms' => 'bottom',
    'shoes' => 'pair of shoes',
    'outerwear' => 'layer',
    'dresses' => 'dress',
    _ => label.toLowerCase(),
  };
}

const seedGoal = 14;

const seedTargets = <SeedTarget>[
  SeedTarget('tops', 'Tops', 5),
  SeedTarget('bottoms', 'Bottoms', 4),
  SeedTarget('shoes', 'Shoes', 3),
  SeedTarget('outerwear', 'Outerwear', 2),
];

/// The six categories the add/verify forms offer (Stitch order). The backend
/// also has `bags` / `jewelry`; a scan that lands there keeps its category —
/// the forms add it as an extra chip rather than re-filing it.
const seedFormCategories = <(String, String)>[
  ('tops', 'Tops'),
  ('bottoms', 'Bottoms'),
  ('dresses', 'Dresses'),
  ('outerwear', 'Outerwear'),
  ('shoes', 'Shoes'),
  ('accessories', 'Accessories'),
];

String seedCategoryLabel(String category) {
  for (final (value, label) in seedFormCategories) {
    if (value == category) return label;
  }
  return category.isEmpty
      ? category
      : '${category[0].toUpperCase()}${category.substring(1)}';
}

/// Per-category counts of the user's real (non-starter) items.
class SeedProgress {
  const SeedProgress(this.counts);

  factory SeedProgress.of(Iterable<String> categories) {
    final counts = <String, int>{};
    for (final c in categories) {
      counts[c] = (counts[c] ?? 0) + 1;
    }
    return SeedProgress(counts);
  }

  final Map<String, int> counts;

  int get total => counts.values.fold(0, (a, b) => a + b);
  int countOf(String category) => counts[category] ?? 0;
  int get remaining => (seedGoal - total).clamp(0, seedGoal);
  bool get complete => total >= seedGoal;

  /// The target furthest from done (first in [seedTargets] order on a tie),
  /// or null once every target is met.
  SeedTarget? get biggestGap {
    SeedTarget? best;
    var bestGap = 0;
    for (final t in seedTargets) {
      final gap = t.target - countOf(t.category);
      if (gap > bestGap) {
        best = t;
        bestGap = gap;
      }
    }
    return best;
  }

  /// The batch screen's headline: "Almost there. Add 2 more tops."
  String get headline {
    if (total == 0) return 'Start your curated wardrobe';
    if (complete) return 'Your wardrobe seed is ready.';
    final gap = biggestGap;
    final ask = gap == null
        ? 'Add $remaining more ${remaining == 1 ? 'piece' : 'pieces'}.'
        : '${gap.more(gap.target - countOf(gap.category))}.';
    return remaining <= 6 ? 'Almost there. $ask' : ask;
  }
}

/// The user's real items — the seed counts and the duplicate check both read
/// it. One page of 200 covers it: the free plan stops at 30, and a new user
/// with more than 200 real items isn't seeding a wardrobe. Invalidate after
/// adding or removing items.
final seedWardrobeProvider = FutureProvider<List<WardrobeItem>>((ref) async {
  ref.watch(sessionEpochProvider);
  final result = await ref
      .read(wardrobeServiceProvider)
      .getItems(isStarter: false, limit: 200);
  return result.items;
});

/// Two items "look like the same piece" when they share category, colour and
/// garment type ("white · tops · oxford shirt"). Items with no garment type
/// never match — "white tops" is too broad to call a duplicate. A heuristic,
/// not image matching: the user always gets to keep both.
String? seedDuplicateKey({
  required String category,
  String? color,
  String? subcategory,
}) {
  final kind = (subcategory ?? '').trim().toLowerCase();
  if (kind.isEmpty) return null;
  return '${category.trim().toLowerCase()}|'
      '${(color ?? '').trim().toLowerCase()}|$kind';
}

// ─── Colours ─────────────────────────────────────────────────────────

/// A named swatch. [name] is what's saved as `color_name` — lower-case, the
/// same vocabulary the scanner answers in ("navy", "white").
class SeedColour {
  const SeedColour(this.name, this.color);

  final String name;
  final Color color;

  String get label => name.isEmpty
      ? name
      : name
            .split(RegExp(r'\s+'))
            .map(
              (w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}',
            )
            .join(' ');

  String get hex =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// The "Add an item" palette: two rows of six, lights to darks then the
/// colours.
const seedPalette = <SeedColour>[
  SeedColour('white', Color(0xFFFFFFFF)),
  SeedColour('cream', Color(0xFFF3EADB)),
  SeedColour('beige', Color(0xFFE3D3B8)),
  SeedColour('camel', Color(0xFFC9A063)),
  SeedColour('brown', Color(0xFF6B4530)),
  SeedColour('black', Color(0xFF2A1810)),
  SeedColour('grey', Color(0xFF9C9A95)),
  SeedColour('navy', Color(0xFF22324E)),
  SeedColour('blue', Color(0xFF3F67A8)),
  SeedColour('olive', Color(0xFF4F6638)),
  SeedColour('rust', Color(0xFFB5533A)),
  SeedColour('burgundy', Color(0xFF6E1F2E)),
];

/// Colours the scanner may name that aren't in [seedPalette], so a detected
/// colour still gets a true-ish swatch.
const _moreColours = <String, Color>{
  'beige': Color(0xFFE3D3B8),
  'ivory': Color(0xFFFAF4E6),
  'tan': Color(0xFFC8A27A),
  'khaki': Color(0xFFBDAE82),
  'grey': Color(0xFF9C9A95),
  'gray': Color(0xFF9C9A95),
  'charcoal': Color(0xFF3F3F3F),
  'blue': Color(0xFF3F67A8),
  'light blue': Color(0xFFA9C6E4),
  'denim': Color(0xFF4A6489),
  'green': Color(0xFF4E7A4A),
  'red': Color(0xFFB3261E),
  'burgundy': Color(0xFF6E1F2E),
  'pink': Color(0xFFE6A6B4),
  'purple': Color(0xFF6E4C8C),
  'yellow': Color(0xFFE6C452),
  'orange': Color(0xFFDC7F3A),
  'gold': Color(0xFFC9A44C),
  'silver': Color(0xFFC0C0C0),
  'multi': Color(0xFFB9A89A),
};

/// The swatch for a colour name: the palette's, else a known colour, else a
/// neutral stone so an unfamiliar name still shows (labelled) as a swatch.
SeedColour seedColourFor(String name) {
  final key = name.trim().toLowerCase();
  for (final c in seedPalette) {
    if (c.name == key) return c;
  }
  return SeedColour(key, _moreColours[key] ?? const Color(0xFFB9A89A));
}

/// The verify sheet's six swatches: the detected colour first, then the
/// palette's most-worn colours to switch to.
List<SeedColour> seedVerifySwatches(String detected) {
  const preferred = [
    'camel',
    'cream',
    'black',
    'navy',
    'olive',
    'rust',
    'white',
    'brown',
  ];
  final first = seedColourFor(detected);
  final rest = preferred
      .where((n) => n != first.name)
      .map(seedColourFor)
      .take(5);
  return [first, ...rest];
}

/// `color_hex` to save with a colour name, or null for a name we have no
/// true swatch for (better no hex than a made-up one).
String? seedKnownHex(String name) {
  final key = name.trim().toLowerCase();
  for (final c in seedPalette) {
    if (c.name == key) return c.hex;
  }
  final known = _moreColours[key];
  return known == null ? null : SeedColour(key, known).hex;
}
