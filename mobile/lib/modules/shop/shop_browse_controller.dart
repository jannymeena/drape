import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/models/api_error.dart';
import '../../shared/providers/network_provider.dart';
import '../../shared/providers/session_epoch.dart';
import 'models/browse.dart';
import 'shop_service.dart';

class ShopBrowseState {
  const ShopBrowseState({
    this.filters = const ShopFilters(),
    this.browse,
    this.loading = true,
    this.loadingMore = false,
    this.error,
    this.offline = false,
    this.saved = const [],
  });

  final ShopFilters filters;
  final ShopBrowse? browse;
  final bool loading;
  final bool loadingMore;

  /// Couldn't reach the shop and nothing cached to show.
  final String? error;

  /// Showing the last catalogue we fetched because the shop can't be reached.
  final bool offline;

  /// The user's saved items as last fetched — shown offline.
  final List<BrowseProduct> saved;

  ShopBrowseState copyWith({
    ShopFilters? filters,
    ShopBrowse? Function()? browse,
    bool? loading,
    bool? loadingMore,
    String? Function()? error,
    bool? offline,
    List<BrowseProduct>? saved,
  }) => ShopBrowseState(
    filters: filters ?? this.filters,
    browse: browse != null ? browse() : this.browse,
    loading: loading ?? this.loading,
    loadingMore: loadingMore ?? this.loadingMore,
    error: error != null ? error() : this.error,
    offline: offline ?? this.offline,
    saved: saved ?? this.saved,
  );
}

/// The Shop tab: loads `GET /shop/browse` for the current filters, pages the
/// results, toggles wishlist hearts in place, and — when the shop can't be
/// reached — falls back to the last unfiltered catalogue and saved items it
/// kept (the design's offline state).
class ShopBrowseController extends StateNotifier<ShopBrowseState> {
  ShopBrowseController(this._ref) : super(const ShopBrowseState()) {
    load();
  }

  final Ref _ref;
  static const _cacheKey = 'shop_browse_cache_v1';
  static const _savedKey = 'shop_saved_cache_v1';
  static const _pageSize = 20;
  int _request = 0;

  Dio get _dio => _ref.read(dioProvider);

  Future<ShopBrowse> _fetch(ShopFilters f, {int offset = 0}) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/shop/browse',
      queryParameters: {...f.toQuery(), 'limit': _pageSize, 'offset': offset},
      options: Options(listFormat: ListFormat.multi),
    );
    return ShopBrowse.fromJson(r.data!);
  }

  Future<void> load() async {
    final filters = state.filters;
    final id = ++_request;
    state = state.copyWith(loading: true, error: () => null);
    try {
      final b = await _fetch(filters);
      if (id != _request) return; // a newer filter change won
      state = state.copyWith(browse: () => b, loading: false, offline: false);
      if (filters.isEmpty) unawaited(_cache(_cacheKey, b));
      unawaited(_refreshSaved());
    } on DioException catch (e) {
      if (id != _request) return;
      final err = ApiException.fromDio(e);
      final offline = err.code == 'network' || err.code == 'timeout';
      // Offline: the design's "Shop is taking a break" — the saved items
      // kept from the last visit (and the last catalogue, if any).
      final cached = offline ? await _cached() : null;
      final saved = offline ? await _cachedSaved() : const <BrowseProduct>[];
      state = state.copyWith(
        loading: false,
        browse: () => cached ?? state.browse,
        offline: offline,
        saved: saved,
        error: () => offline ? null : err.message,
      );
    }
  }

  Future<void> loadMore() async {
    final b = state.browse;
    if (b == null || !b.hasMore || state.loadingMore || state.offline) return;
    state = state.copyWith(loadingMore: true);
    try {
      final next = await _fetch(state.filters, offset: b.results.length);
      state = state.copyWith(
        loadingMore: false,
        browse: () => b.copyWith(results: [...b.results, ...next.results]),
      );
    } on DioException {
      state = state.copyWith(loadingMore: false);
    }
  }

  void setFilters(ShopFilters filters) {
    if (filters == state.filters) return;
    state = state.copyWith(filters: filters);
    load();
  }

  /// The filter sheet's live "Show N results".
  Future<int?> count(ShopFilters filters) async {
    try {
      final r = await _dio.get<Map<String, dynamic>>(
        '/shop/browse/count',
        queryParameters: filters.toQuery(),
        options: Options(listFormat: ListFormat.multi),
      );
      return r.data!['count'] as int;
    } on DioException {
      return null;
    }
  }

  /// Heart on a card: saved ↔ not, everywhere the product shows.
  Future<void> toggleWishlist(BrowseProduct p) async {
    final adding = !p.wishlisted;
    _mark(p.id, adding);
    try {
      final service = _ref.read(shopServiceProvider);
      if (adding) {
        await service.addToWishlist(p.id);
      } else {
        await service.removeFromWishlist(p.id);
      }
      _ref.invalidate(wishlistProvider);
      unawaited(_refreshSaved());
    } on ApiException {
      _mark(p.id, !adding);
      rethrow;
    }
  }

  void _mark(String id, bool saved) {
    final b = state.browse;
    if (b == null) return;
    List<BrowseProduct> m(List<BrowseProduct> l) => [
      for (final p in l) p.id == id ? p.copyWith(wishlisted: saved) : p,
    ];
    state = state.copyWith(
      browse: () => b.copyWith(
        results: m(b.results),
        forYou: m(b.forYou),
        deals: m(b.deals),
        popular: m(b.popular),
      ),
    );
  }

  // ─── Offline cache ────────────────────────────────────────────────────────

  Future<void> _cache(String key, ShopBrowse b) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(_toJson(b)));
  }

  Future<ShopBrowse?> _cached() async {
    final raw = (await SharedPreferences.getInstance()).getString(_cacheKey);
    if (raw == null) return null;
    try {
      return ShopBrowse.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> _refreshSaved() async {
    try {
      final r = await _dio.get<Map<String, dynamic>>('/shop/wishlist');
      final items = [
        for (final e in (r.data!['items'] as List).cast<Map<String, dynamic>>())
          (e['product'] as Map).cast<String, dynamic>()..['wishlisted'] = true,
      ];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_savedKey, jsonEncode(items));
    } on DioException {
      // Keep the last copy.
    }
  }

  Future<List<BrowseProduct>> _cachedSaved() async {
    final raw = (await SharedPreferences.getInstance()).getString(_savedKey);
    if (raw == null) return const [];
    try {
      return [
        for (final p in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
          BrowseProduct.fromJson(p),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Map<String, dynamic> _p(BrowseProduct p) => {
    'id': p.id,
    'name': p.name,
    'brand': p.brand,
    'category': p.category,
    'price_cents': p.priceCents,
    'currency': p.currency,
    'image_url': p.imageUrl,
    'product_url': p.productUrl,
    'retailer': p.retailer,
    'color_name': p.colorName,
    'sizes': p.sizes,
    'original_price_cents': p.originalPriceCents,
    'match': p.match,
    'reason': p.reason,
    'wishlisted': p.wishlisted,
  };

  static Map<String, dynamic> _toJson(ShopBrowse b) => {
    'results': [for (final p in b.results) _p(p)],
    'total': b.results.length,
    'filters_active': 0,
    'gap': b.gap == null
        ? null
        : {
            'category': b.gap!.category,
            'phrase': b.gap!.phrase,
            'pairs_with': b.gap!.pairsWith,
          },
    'for_you': [for (final p in b.forYou) _p(p)],
    'deals': [for (final p in b.deals) _p(p)],
    'popular': const [],
    'colour_facets': b.colourFacets,
    'my_sizes': b.mySizes,
  };
}

final shopBrowseProvider =
    StateNotifierProvider<ShopBrowseController, ShopBrowseState>((ref) {
      ref.watch(sessionEpochProvider);
      return ShopBrowseController(ref);
    });
