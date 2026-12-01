import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../profile/widgets/hub_widgets.dart';
import '../../profile/widgets/profile_edit_sheet.dart' show SheetHeading;
import '../models/browse.dart';
import '../shop_browse_controller.dart';
import '../../../shared/widgets/app_switch.dart';

/// The Shop's filters (`handoff/Shop_Tab/shop_filters_bottom_sheet`):
/// category, colour, price range, occasion, size ("Use my sizes"), on sale
/// only and sort, with a live "Show N results". Pops the chosen filters.
Future<ShopFilters?> showShopFiltersSheet(
  BuildContext context, {
  required ShopFilters current,
  required List<String> colourFacets,
  required Map<String, String> mySizes,
  bool saleAvailable = true,
}) => AppBottomSheet.show<ShopFilters>(
  context,
  builder: (_) => _FiltersSheet(
    current: current,
    colourFacets: colourFacets,
    mySizes: mySizes,
    saleAvailable: saleAvailable,
  ),
);

const shopCategories = [
  ('tops', 'Tops'),
  ('bottoms', 'Bottoms'),
  ('dresses', 'Dresses'),
  ('outerwear', 'Outerwear'),
  ('shoes', 'Shoes'),
  ('accessories', 'Accessories'),
];

const shopOccasions = [
  ('work', 'Work'),
  ('casual', 'Casual'),
  ('evening', 'Evening'),
  ('weekend', 'Weekend'),
  ('travel', 'Travel'),
];

const shopSorts = [
  ('best_match', 'Best match'),
  ('price_asc', 'Price: Low to high'),
  ('price_desc', 'Price: High to low'),
  ('newest', 'Newest arrivals'),
];

const _sizes = ['XS', 'S', 'M', 'L', 'XL'];

/// Swatches for the colour families the backend reports.
const shopSwatches = <String, Color>{
  'black': Color(0xFF1C1A19),
  'white': Color(0xFFFFFFFF),
  'grey': Color(0xFF9C9A95),
  'charcoal': Color(0xFF3F3F3F),
  'navy': Color(0xFF22324E),
  'cream': Color(0xFFF3EADB),
  'ivory': Color(0xFFFAF4E6),
  'beige': Color(0xFFE3D3B8),
  'stone': Color(0xFFCFC3AE),
  'taupe': Color(0xFFA39382),
  'khaki': Color(0xFFBDAE82),
  'camel': Color(0xFFC9A063),
  'brown': Color(0xFF6B4530),
  'chocolate': Color(0xFF4A2C1D),
  'mocha': Color(0xFF7A5A45),
  'tan': Color(0xFFC8A27A),
  'denim': Color(0xFF4A6489),
  'stonewash': Color(0xFF8AA0B8),
  'slate': Color(0xFF6D7B86),
  'silver': Color(0xFFC0C0C0),
  'ecru': Color(0xFFEDE3CF),
  'oatmeal': Color(0xFFE6DAC3),
  'sand': Color(0xFFD9C7A7),
  'nude': Color(0xFFE2C1A8),
  'pink': Color(0xFFE6A6B4),
  'red': Color(0xFFB3261E),
  'burgundy': Color(0xFF6E1F2E),
  'wine': Color(0xFF722F37),
  'plum': Color(0xFF5E3A59),
  'purple': Color(0xFF6E4C8C),
  'lilac': Color(0xFFC8A8D8),
  'blue': Color(0xFF3F67A8),
  'green': Color(0xFF4E7A4A),
  'forest': Color(0xFF2F4F3A),
  'olive': Color(0xFF708238),
  'sage': Color(0xFF9CAF88),
  'yellow': Color(0xFFE6C452),
  'mustard': Color(0xFFD9A520),
  'orange': Color(0xFFDC7F3A),
  'rust': Color(0xFFB5533A),
  'gold': Color(0xFFC9A44C),
  'emerald': Color(0xFF2E7D5B),
  'mint': Color(0xFFBDE3CF),
  'teal': Color(0xFF2E7D7D),
  'coral': Color(0xFFF08A6C),
};

String familyLabel(String f) =>
    f.isEmpty ? f : '${f[0].toUpperCase()}${f.substring(1)}';

class _FiltersSheet extends ConsumerStatefulWidget {
  const _FiltersSheet({
    required this.current,
    required this.colourFacets,
    required this.mySizes,
    this.saleAvailable = true,
  });

  final ShopFilters current;
  final List<String> colourFacets;
  final Map<String, String> mySizes;

  /// Something in the shop is on sale: offers "On sale only".
  final bool saleAvailable;

  @override
  ConsumerState<_FiltersSheet> createState() => _FiltersSheetState();
}

class _FiltersSheetState extends ConsumerState<_FiltersSheet> {
  late ShopFilters _f = widget.current;
  int? _count;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _recount();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _set(ShopFilters f) {
    setState(() => _f = f);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _recount);
  }

  Future<void> _recount() async {
    final asked = _f;
    final n = await ref.read(shopBrowseProvider.notifier).count(asked);
    if (mounted && asked == _f) setState(() => _count = n);
  }

  Set<String> _toggle(Set<String> s, String v) =>
      s.contains(v) ? ({...s}..remove(v)) : {...s, v};

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colours = [
      ...widget.colourFacets.where(shopSwatches.containsKey),
      ..._f.colours.where((c) => !widget.colourFacets.contains(c)),
    ];
    final mine = widget.mySizes.entries
        .map((e) => '${familyLabel(e.key)} ${e.value}')
        .join(' · ');
    final lo = _f.priceMin ?? 0;
    final hi = _f.priceMax ?? ShopFilters.priceCeiling;
    return AppBottomSheet(
      title: 'Filters',
      heightFactor: 0.92,
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 54,
            child: FilledButton(
              onPressed: _count == 0
                  ? null
                  : () => Navigator.of(context).pop(_f),
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.espressoDark,
                disabledBackgroundColor: context.colors.taupeSoft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _count == null
                        ? 'Show results'
                        : _count == 0
                        ? 'No results'
                        : 'Show $_count result${_count == 1 ? '' : 's'}',
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward, size: 18),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: _f.activeCount == 0 ? null : () => _set(_f.cleared()),
            child: const Text('Clear all filters'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _f.activeCount == 0
                      ? 'No filters set'
                      : '${_f.activeCount} selected',
                  style: HubText.subtitle(context).copyWith(fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: _f.activeCount == 0
                    ? null
                    : () => _set(_f.cleared()),
                child: const Text('Reset'),
              ),
            ],
          ),
          const SheetHeading('Category'),
          _Chips(
            options: shopCategories,
            selected: _f.categories,
            onTap: (v) =>
                _set(_f.copyWith(categories: _toggle(_f.categories, v))),
          ),
          const SizedBox(height: 12),
          const SheetHeading('Colour'),
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              for (final c in colours)
                GestureDetector(
                  onTap: () =>
                      _set(_f.copyWith(colours: _toggle(_f.colours, c))),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: shopSwatches[c] ?? context.colors.sand,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _f.colours.contains(c)
                                ? context.colors.espressoDark
                                : context.colors.taupeSoft,
                            width: _f.colours.contains(c) ? 3 : 1,
                          ),
                        ),
                        child: _f.colours.contains(c)
                            ? Icon(
                                Icons.check,
                                size: 18,
                                color:
                                    (shopSwatches[c]?.computeLuminance() ?? 1) >
                                        0.5
                                    ? context.colors.ink
                                    : context.colors.onAccent,
                              )
                            : null,
                      ),
                      const SizedBox(height: 4),
                      Text(familyLabel(c), style: HubText.subtitle(context)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(child: SheetHeading('Price range')),
              Text(
                '\$${lo.round()} – ${hi >= ShopFilters.priceCeiling ? '\$500+' : '\$${hi.round()}'}',
                style: text.titleSmall,
              ),
            ],
          ),
          RangeSlider(
            values: RangeValues(lo, hi),
            min: 0,
            max: ShopFilters.priceCeiling,
            divisions: 50,
            activeColor: context.colors.espressoDark,
            inactiveColor: context.colors.sand,
            onChanged: (r) => _set(
              _f.copyWith(
                priceMin: () => r.start <= 0 ? null : r.start,
                priceMax: () =>
                    r.end >= ShopFilters.priceCeiling ? null : r.end,
              ),
            ),
          ),
          const SheetHeading('Occasion'),
          _Chips(
            options: shopOccasions,
            selected: _f.occasions,
            onTap: (v) =>
                _set(_f.copyWith(occasions: _toggle(_f.occasions, v))),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(child: SheetHeading('Size')),
              Text('Use my sizes', style: HubText.title(context)),
              const SizedBox(width: 10),
              AppSwitch(
                value: _f.mySizes,
                onChanged: widget.mySizes.isEmpty
                    ? null
                    : (v) => _set(_f.copyWith(mySizes: v)),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: context.colors.ivoryDim,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  widget.mySizes.isEmpty
                      ? Icons.info_outline
                      : Icons.verified_outlined,
                  size: 18,
                  color: context.colors.sage,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.mySizes.isEmpty
                        ? 'Add your sizes in Profile to filter by them.'
                        : 'Your sizes from Profile: $mine',
                    style: HubText.subtitle(context),
                  ),
                ),
              ],
            ),
          ),
          if (!_f.mySizes)
            _Chips(
              options: [for (final s in _sizes) (s, s)],
              selected: _f.sizes,
              onTap: (v) => _set(_f.copyWith(sizes: _toggle(_f.sizes, v))),
            ),
          // Hidden while nothing in the shop is marked down (the feed may
          // carry no original prices) — unless it's already on.
          if (widget.saleAvailable || _f.onSale) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'On sale only',
                          style: HubText.title(context).copyWith(fontSize: 14),
                        ),
                        Text(
                          'Only items marked down by the store',
                          style: HubText.subtitle(context),
                        ),
                      ],
                    ),
                  ),
                  AppSwitch(
                    value: _f.onSale,
                    onChanged: (v) => _set(_f.copyWith(onSale: v)),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          const SheetHeading('Sort by'),
          for (final (value, label) in shopSorts)
            InkWell(
              onTap: () => _set(_f.copyWith(sort: value)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: HubText.title(context).copyWith(fontSize: 14),
                      ),
                    ),
                    Icon(
                      _f.sort == value
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: _f.sort == value
                          ? context.colors.espressoDark
                          : context.colors.taupe,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({
    required this.options,
    required this.selected,
    required this.onTap,
  });

  final List<(String, String)> options;
  final Set<String> selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (value, label) in options)
        GestureDetector(
          onTap: () => onTap(value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: selected.contains(value)
                  ? context.colors.espressoDark
                  : context.colors.ivoryWarm,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected.contains(value)) ...[
                  Icon(Icons.check, size: 16, color: context.colors.onAccent),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: HubText.title(context).copyWith(
                    fontSize: 14,
                    color: selected.contains(value)
                        ? context.colors.onAccent
                        : context.colors.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
