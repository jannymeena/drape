import '../onboarding/models/blueprint_options.dart';
import '../onboarding/models/body_shapes.dart';
import 'models/profile_hub.dart';

/// The hub's one-line read-backs of stored answers ("Tone 5 · Warm", "Tops
/// S · Bottoms 28"), in the labels the Style Blueprint showed. "Not set" when
/// unanswered.
class ProfileLabels {
  ProfileLabels._();

  static const notSet = 'Not set';

  static String? _pick(List<(String?, String)> options, String? value) {
    for (final (v, label) in options) {
      if (v == value) return label;
    }
    return null;
  }

  static String? _rec(
    List<({String value, String label})> options,
    String? value,
  ) {
    for (final o in options) {
      if (o.value == value) return o.label;
    }
    return null;
  }

  /// Budget bands (Profile → Brands and budget).
  static const budgetBands =
      <({String value, String symbol, String label, String detail})>[
        (
          value: 'under_50',
          symbol: r'$',
          label: r'Under $50',
          detail: 'Thrift, high-street basics, everyday staples',
        ),
        (
          value: '50_150',
          symbol: r'$$',
          label: r'$50 to $150',
          detail: 'Contemporary essentials, COS, Arket, Everlane',
        ),
        (
          value: '150_400',
          symbol: r'$$$',
          label: r'$150 to $400',
          detail: 'Premium tailoring, Theory, Totême, Massimo Dutti',
        ),
        (
          value: '400_plus',
          symbol: r'$$$$',
          label: r'$400+',
          detail: 'Designer investment pieces, Lemaire, bespoke atelier',
        ),
      ];

  static List<(String, String)> fitTops(String? shoppingStyle) =>
      switch (bodyShapeSetFor(shoppingStyle)) {
        BodyShapeSet.womens => blueprintFitTopsWomens,
        BodyShapeSet.mens => blueprintFitTopsMens,
        BodyShapeSet.neutral => blueprintFitTopsNeutral,
      };

  static List<(String, String)> fitBottoms(String? shoppingStyle) =>
      switch (bodyShapeSetFor(shoppingStyle)) {
        BodyShapeSet.womens => blueprintFitBottomsWomens,
        BodyShapeSet.mens => blueprintFitBottomsMens,
        BodyShapeSet.neutral => blueprintFitBottomsNeutral,
      };

  static List<({String value, String label, String asset})> aesthetics(
    String? shoppingStyle,
  ) => shoppingStyle == 'mens'
      ? blueprintAestheticsMens
      : blueprintAestheticsWomens;

  static String gender(StyleProfile p) =>
      _pick(blueprintShoppingStyles, p.shoppingStyle) ?? notSet;

  static String age(StyleProfile p) =>
      p.ageRange == null || p.ageRange == 'prefer_not_to_say'
      ? (p.ageRange == null ? notSet : 'Prefer not to say')
      : _pick(blueprintAgeRanges, p.ageRange) ?? p.ageRange!;

  static String bodyShape(StyleProfile p) =>
      bodyShapeLabel(p.bodyShape, p.shoppingStyle) ?? notSet;

  static String skin(StyleProfile p) {
    final undertone = blueprintUndertones
        .where((u) => u.value == p.undertone)
        .map((u) => u.label)
        .firstOrNull;
    final parts = [if (p.skinShade != null) 'Tone ${p.skinShade}', ?undertone];
    return parts.isEmpty ? notSet : parts.join(' · ');
  }

  static String measurements(int added) => '$added of 8 added';

  static String sizes(Sizes s) {
    final parts = [
      if ((s.tops ?? '').isNotEmpty) 'Tops ${s.tops}',
      if ((s.bottoms ?? '').isNotEmpty) 'Bottoms ${s.bottoms}',
      if ((s.dresses ?? '').isNotEmpty) 'Dresses ${s.dresses}',
      if ((s.shoes ?? '').isNotEmpty) 'Shoes ${s.shoes}',
    ];
    return parts.isEmpty ? notSet : parts.take(2).join(' · ');
  }

  static String styles(StyleProfile p) {
    final all = [...blueprintAestheticsMens, ...blueprintAestheticsWomens];
    final labels = [
      for (final v in p.styleAesthetics)
        all.where((a) => a.value == v).map((a) => a.label).firstOrNull ?? v,
    ];
    return labels.isEmpty ? notSet : labels.toSet().join(', ');
  }

  /// The header's style line ("Minimalist · Smart Casual").
  static String? styleLine(StyleProfile p) {
    final s = styles(p);
    if (s == notSet) return null;
    return s.split(', ').take(2).join(' · ');
  }

  static String colours(StyleProfile p) {
    final labels = [
      for (final v in p.colorPalettes)
        blueprintPalettes
                .where((c) => c.value == v)
                .map((c) => c.label)
                .firstOrNull ??
            v,
    ];
    return labels.isEmpty ? notSet : labels.join(', ');
  }

  static String fit(StyleProfile p) {
    final tops = _pick(fitTops(p.shoppingStyle), p.fitTops);
    final bottoms = _pick(fitBottoms(p.shoppingStyle), p.fitBottoms);
    if (tops == null && bottoms == null) return notSet;
    return [
      if (tops != null) '$tops tops',
      if (bottoms != null) '$bottoms bottoms',
    ].join(' · ');
  }

  static String accessories(StyleProfile p) =>
      blueprintAccessories
          .where((a) => a.value == p.accessories)
          .map((a) => a.label)
          .firstOrNull ??
      notSet;

  static String brandsAndBudget(StyleProfile p) {
    final brand = blueprintBrandTiers
        .where((b) => b.value == p.brandTier)
        .map((b) => b.label)
        .firstOrNull;
    final band = budgetBands
        .where((b) => b.value == p.budgetBand)
        .map((b) => b.label)
        .firstOrNull;
    final parts = [?brand, ?band];
    return parts.isEmpty ? notSet : parts.join(' · ');
  }

  static String work(StyleProfile p) {
    final job = p.occupations.isEmpty
        ? null
        : (p.occupations.first == 'other' &&
                  (p.occupationOther ?? '').isNotEmpty
              ? p.occupationOther
              : _rec(blueprintOccupations, p.occupations.first));
    final code = _rec(blueprintDressCodes, p.dressCode);
    final parts = [?job, ?code];
    return parts.isEmpty ? notSet : parts.join(' · ');
  }

  static String goals(StyleProfile p) {
    final labels = [
      for (final v in p.threeMonthFeelings)
        ?_pick(blueprintThreeMonthFeelings, v),
      for (final v in p.styleGoals) ?_pick(blueprintStyleGoals, v),
    ];
    if (labels.isEmpty) return notSet;
    return labels.length == 1
        ? labels.first
        : '${labels.first} + ${labels.length - 1}';
  }

  /// "Last changed Oct 12".
  static String? lastChanged(DateTime? when) {
    if (when == null) return null;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return 'Last changed ${months[when.month - 1]} ${when.day}';
  }

  static String initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}
