import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/buy_pill.dart';
import '../../profile/profile_hub_service.dart';
import '../../profile/screens/profile_hub_screen.dart'
    show ProfileAvatar, ProfileHubScreen;
import '../models/browse.dart';
import '../shop_browse_controller.dart';
import '../widgets/shop_filters_sheet.dart';
import '../widgets/shop_product_card.dart';
import '../widgets/wishlist_toast.dart';
import 'buy_dont_buy_scan_screen.dart';
import 'wishlist_screen.dart';

/// The Shop tab (`handoff/Shop_Tab/shop_curated_deals`): search, filter chips,
/// the Gap Analyzer card, Buy or Don't Buy, For you, Deals (only when the
/// feeds carry sale prices), and Curated essentials — with the no-matches
/// and offline states from the same designs.
class ShopFeedScreen extends ConsumerStatefulWidget {
  static const path = '/shop';
  static const name = 'shop_feed';

  const ShopFeedScreen({super.key});

  @override
  ConsumerState<ShopFeedScreen> createState() => _ShopFeedScreenState();
}

class _ShopFeedScreenState extends ConsumerState<ShopFeedScreen> {
  final _search = TextEditingController();
  bool _searching = false;
  Timer? _debounce;

  @override
  void dispose() {
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  ShopBrowseController get _c => ref.read(shopBrowseProvider.notifier);

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _c.setFilters(ref.read(shopBrowseProvider).filters.copyWith(query: text));
    });
  }

  Future<void> _openFilters() async {
    final s = ref.read(shopBrowseProvider);
    final picked = await showShopFiltersSheet(
      context,
      current: s.filters,
      colourFacets: s.browse?.colourFacets ?? const [],
      mySizes: s.browse?.mySizes ?? const {},
    );
    if (picked != null) _c.setFilters(picked);
  }

  Future<void> _heart(BrowseProduct p) async {
    try {
      await _c.toggleWishlist(p);
      if (mounted) showWishlistToast(context, added: !p.wishlisted);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  void _open(BrowseProduct p) {
    if (p.productUrl.isNotEmpty) openProductLink(context, p.productUrl);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(shopBrowseProvider);
    final b = s.browse;
    final f = s.filters;
    final rows3 = _rowExtent(MediaQuery.sizeOf(context).width) * 3;
    return Scaffold(
      backgroundColor: AppColors.ivory,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.espresso,
          onRefresh: _c.load,
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              // Fetch the next page while the last 3 rows are still below
              // the screen, so it's there before the user reaches the end.
              if (n.metrics.axis == Axis.vertical &&
                  n.metrics.pixels > n.metrics.maxScrollExtent - rows3) {
                _c.loadMore();
              }
              return false;
            },
            child: CustomScrollView(
              // Build (and start loading photos for) 3 rows past the screen.
              scrollCacheExtent: ScrollCacheExtent.pixels(rows3),
              slivers: [
                SliverToBoxAdapter(child: _topBar(context)),
                if (_searching)
                  SliverToBoxAdapter(child: _searchField(context)),
                if (s.offline) ...[
                  SliverToBoxAdapter(child: _OfflineBanner(onSync: _c.load)),
                  SliverToBoxAdapter(
                    child: _Message(
                      icon: Icons.cloud_off_outlined,
                      title: 'Shop is taking a break.',
                      body:
                          'We couldn’t reach our partner stores for live prices and stock right now.',
                      action: 'Check Connection',
                      onAction: _c.load,
                      link: 'View Saved Items (Wishlist)',
                      onLink: () => context.pushNamed(WishlistScreen.name),
                    ),
                  ),
                  if (s.saved.isNotEmpty) ...[
                    _heading(
                      context,
                      'Saved on this phone',
                      trailing: '${s.saved.length} available offline',
                      icon: Icons.bookmark_border,
                    ),
                    _grid(s.saved, badge: (_) => 'Cached', hearts: false),
                  ],
                ] else if (s.error != null && b == null)
                  SliverToBoxAdapter(
                    child: _Message(
                      icon: Icons.error_outline,
                      title: 'Couldn’t load the shop',
                      body: s.error!,
                      action: 'Try again',
                      onAction: _c.load,
                    ),
                  )
                else if (b == null)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AppColors.espresso,
                      ),
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(child: _filterBar(context, f)),
                  if (b.total == 0 && !s.loading) ...[
                    SliverToBoxAdapter(
                      child: _Message(
                        icon: Icons.filter_alt_off_outlined,
                        title: f.query.isNotEmpty && f.activeCount == 0
                            ? 'Nothing matches “${f.query}”'
                            : 'No matches for those filters',
                        body: _noMatchText(f),
                        action: 'Clear Filters',
                        onAction: () {
                          _search.clear();
                          _c.setFilters(
                            const ShopFilters().copyWith(sort: f.sort),
                          );
                        },
                        link: 'Browse all curated essentials',
                        onLink: () {
                          _search.clear();
                          _c.setFilters(const ShopFilters());
                        },
                      ),
                    ),
                    if (b.popular.isNotEmpty) ...[
                      _heading(
                        context,
                        'Popular in your palette',
                        icon: Icons.palette_outlined,
                      ),
                      _carousel(b.popular, badge: _matchBadge),
                    ],
                  ] else ...[
                    if (f.isEmpty) ...[
                      if (b.gap case final gap?)
                        SliverToBoxAdapter(
                          child: _GapCard(
                            gap: gap,
                            onSeeAll: () => _c.setFilters(
                              f.copyWith(categories: {gap.category}),
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(
                        child: _BuyDontBuyRow(
                          onTap: () =>
                              context.pushNamed(BuyDontBuyScanScreen.name),
                        ),
                      ),
                      if (b.forYou.isNotEmpty) ...[
                        _heading(
                          context,
                          'For you',
                          subtitle: 'Picked for your palette, fit and wardrobe',
                          serif: true,
                        ),
                        _carousel(b.forYou, badge: _matchBadge),
                      ],
                      if (b.deals.isNotEmpty) ...[
                        _heading(
                          context,
                          'Deals on things you need',
                          serif: true,
                        ),
                        _carousel(b.deals, sale: true),
                        SliverToBoxAdapter(child: _commission(context)),
                      ],
                    ],
                    _heading(
                      context,
                      f.isEmpty ? 'Curated essentials' : 'Results',
                      trailing:
                          'Showing ${b.total} result${b.total == 1 ? '' : 's'}',
                      serif: true,
                    ),
                    if (s.loading)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.espresso,
                            ),
                          ),
                        ),
                      )
                    else
                      _grid(b.results),
                    if (s.loadingMore)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.espresso,
                            ),
                          ),
                        ),
                      ),
                  ],
                  SliverToBoxAdapter(child: _commission(context)),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String? _matchBadge(BrowseProduct p) =>
      p.match != null ? '${p.match}% Match' : p.reason;

  String _noMatchText(ShopFilters f) {
    final what = f.categories.isEmpty
        ? 'pieces'
        : f.categories.map((c) => c.toLowerCase()).join(' or ');
    final parts = [
      if (f.colours.isNotEmpty) 'in ${f.colours.join(' or ')}',
      if (f.priceMax != null) 'under \$${f.priceMax!.round()}',
      if (f.priceMin != null) 'over \$${f.priceMin!.round()}',
      if (f.onSale) 'on sale',
    ];
    return 'We couldn’t find any $what ${parts.join(' ')} that match${f.query.isEmpty ? '' : ' “${f.query}”'}. '
        'Try fewer filters.';
  }

  // ─── Pieces ─────────────────────────────────────────────────────────────

  Widget _topBar(BuildContext context) {
    final hub = ref.watch(profileHubProvider).valueOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Shop',
              style: Theme.of(context).textTheme.headlineLarge,
            ),
          ),
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search the shop',
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching && _search.text.isNotEmpty) {
                _search.clear();
                _onSearch('');
              }
            }),
            icon: Icon(
              _searching ? Icons.close : Icons.search,
              color: AppColors.inkSoft,
            ),
          ),
          IconButton(
            tooltip: 'Saved items',
            onPressed: () => context.pushNamed(WishlistScreen.name),
            icon: const Icon(Icons.favorite_border, color: AppColors.inkSoft),
          ),
          GestureDetector(
            onTap: () => context.goNamed(ProfileHubScreen.name),
            child: ProfileAvatar(
              url: hub?.account.avatarUrl,
              name: hub?.account.displayName ?? '',
              size: 34,
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchField(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: TextField(
      controller: _search,
      autofocus: true,
      onChanged: _onSearch,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search brands, pieces, colours…',
        prefixIcon: const Icon(Icons.search, color: AppColors.espressoDark),
        filled: true,
        fillColor: AppColors.ivoryWarm,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        isDense: true,
      ),
    ),
  );

  Widget _filterBar(BuildContext context, ShopFilters f) {
    final chips = <(String, ShopFilters)>[
      for (final c in f.categories)
        (
          'Category: ${familyLabel(c)}',
          f.copyWith(categories: {...f.categories}..remove(c)),
        ),
      for (final c in f.colours)
        (familyLabel(c), f.copyWith(colours: {...f.colours}..remove(c))),
      if (f.priceMin != null || f.priceMax != null)
        (
          f.priceMin == null
              ? 'Under \$${f.priceMax!.round()}'
              : f.priceMax == null
              ? 'Over \$${f.priceMin!.round()}'
              : '\$${f.priceMin!.round()}–\$${f.priceMax!.round()}',
          f.copyWith(priceMin: () => null, priceMax: () => null),
        ),
      for (final o in f.occasions)
        (familyLabel(o), f.copyWith(occasions: {...f.occasions}..remove(o))),
      for (final z in f.sizes)
        ('Size $z', f.copyWith(sizes: {...f.sizes}..remove(z))),
      if (f.mySizes) ('My sizes', f.copyWith(mySizes: false)),
      if (f.onSale) ('On sale', f.copyWith(onSale: false)),
    ];
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        children: [
          ActionChip(
            onPressed: _openFilters,
            avatar: const Icon(
              Icons.tune,
              size: 18,
              color: AppColors.espressoDark,
            ),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Filters'),
                if (f.activeCount > 0) ...[
                  const SizedBox(width: 6),
                  CircleAvatar(
                    radius: 9,
                    backgroundColor: AppColors.espressoDark,
                    child: Text(
                      '${f.activeCount}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.white,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            backgroundColor: AppColors.ivoryWarm,
            side: BorderSide.none,
            shape: const StadiumBorder(),
          ),
          for (final (label, without) in chips) ...[
            const SizedBox(width: 8),
            InputChip(
              label: Text(
                label,
                style: const TextStyle(color: AppColors.white),
              ),
              backgroundColor: AppColors.espressoDark,
              deleteIconColor: AppColors.white,
              side: BorderSide.none,
              shape: const StadiumBorder(),
              onDeleted: () => _c.setFilters(without),
            ),
          ],
          if (chips.isEmpty)
            for (final (value, label) in shopCategories) ...[
              const SizedBox(width: 8),
              ActionChip(
                label: Text(label),
                backgroundColor: AppColors.white,
                side: const BorderSide(color: AppColors.taupeSoft),
                shape: const StadiumBorder(),
                onPressed: () => _c.setFilters(f.copyWith(categories: {value})),
              ),
            ],
        ],
      ),
    );
  }

  Widget _heading(
    BuildContext context,
    String title, {
    String? subtitle,
    String? trailing,
    IconData? icon,
    bool serif = false,
  }) {
    final text = Theme.of(context).textTheme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: AppColors.sage),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    serif ? title : title.toUpperCase(),
                    style: serif
                        ? text.headlineSmall
                        : text.labelMedium?.copyWith(
                            letterSpacing: 1.2,
                            color: AppColors.ink,
                          ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: text.bodySmall?.copyWith(color: AppColors.inkSoft),
                    ),
                ],
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: text.bodySmall?.copyWith(color: AppColors.inkSoft),
              ),
          ],
        ),
      ),
    );
  }

  Widget _carousel(
    List<BrowseProduct> items, {
    String? Function(BrowseProduct)? badge,
    bool sale = false,
  }) => SliverToBoxAdapter(
    child: SizedBox(
      height: sale ? 300 : 280,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) => ShopProductCard(
          product: items[i],
          width: sale ? 170 : 150,
          badge: badge?.call(items[i]),
          saleTag: sale,
          retailerLine: sale,
          onTap: () => _open(items[i]),
          onHeart: () => _heart(items[i]),
        ),
      ),
    ),
  );

  // The results grid's geometry — `_grid` uses the same numbers.
  static const _gridPadding = 20.0;
  static const _gridGap = 14.0;
  static const _gridRowGap = 18.0;
  static const _gridAspect = 0.58;

  /// Height of one row of the 2-up grid on a screen this wide.
  static double _rowExtent(double width) =>
      (width - _gridPadding * 2 - _gridGap) / 2 / _gridAspect + _gridRowGap;

  Widget _grid(
    List<BrowseProduct> items, {
    String? Function(BrowseProduct)? badge,
    bool hearts = true,
  }) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: _gridPadding),
    sliver: SliverGrid(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: _gridGap,
        mainAxisSpacing: _gridRowGap,
        childAspectRatio: _gridAspect,
      ),
      delegate: SliverChildBuilderDelegate(
        (_, i) => ShopProductCard(
          product: items[i],
          badge: badge?.call(items[i]),
          saleTag: true,
          onTap: () => _open(items[i]),
          onHeart: hearts ? () => _heart(items[i]) : null,
        ),
        childCount: items.length,
      ),
    ),
  );

  Widget _commission(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
    child: Row(
      children: [
        const Icon(Icons.info_outline, size: 14, color: AppColors.taupe),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'Zoura may earn a commission when you buy. Your price is never affected.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.taupe),
          ),
        ),
      ],
    ),
  );
}

class _GapCard extends StatelessWidget {
  const _GapCard({required this.gap, required this.onSeeAll});

  final BrowseGap gap;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Material(
        color: AppColors.ivoryDim,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onSeeAll,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: AppColors.sand,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.track_changes,
                    color: AppColors.espressoDark,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Based on your Gap Analyzer: ${gap.phrase}',
                        style: text.titleSmall?.copyWith(color: AppColors.ink),
                      ),
                      if (gap.pairsWith > 0)
                        Text(
                          'Pairs with ${gap.pairsWith} of your pieces',
                          style: text.bodySmall?.copyWith(
                            color: AppColors.inkSoft,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  'See all →',
                  style: text.labelLarge?.copyWith(
                    color: AppColors.espressoDark,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BuyDontBuyRow extends StatelessWidget {
  const _BuyDontBuyRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Material(
        color: AppColors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.taupeSoft),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(
                  Icons.qr_code_scanner,
                  color: AppColors.espressoDark,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Buy or Don’t Buy',
                        style: text.titleSmall?.copyWith(color: AppColors.ink),
                      ),
                      Text(
                        'Scan a piece before you buy — see if it works with your wardrobe',
                        style: text.bodySmall?.copyWith(
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.inkSoft),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.onSync});

  final Future<void> Function() onSync;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: AppColors.ivoryWarm,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off, size: 18, color: AppColors.inkSoft),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Offline · showing what was saved on this phone',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.inkSoft),
            ),
          ),
          TextButton.icon(
            onPressed: onSync,
            icon: const Icon(Icons.sync, size: 16),
            label: const Text('Sync'),
          ),
        ],
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    required this.onAction,
    this.link,
    this.onLink,
  });

  final IconData icon;
  final String title;
  final String body;
  final String action;
  final VoidCallback onAction;
  final String? link;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: const BoxDecoration(
              color: AppColors.ivoryWarm,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 34, color: AppColors.espressoDark),
          ),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: text.headlineSmall),
          const SizedBox(height: 8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: AppColors.inkSoft),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.espressoDark,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(action),
            ),
          ),
          if (link != null)
            TextButton(onPressed: onLink, child: Text('$link →')),
        ],
      ),
    );
  }
}
