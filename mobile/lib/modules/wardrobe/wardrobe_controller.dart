import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/models/api_error.dart';
import '../../shared/providers/session_epoch.dart';
import '../../shared/services/session_store.dart';
import 'image_pick.dart';
import 'models/wardrobe_item.dart';
import 'models/wardrobe_mutations.dart';
import 'wardrobe_service.dart';

/// State for the wardrobe grid. [items] is the loaded page(s) for the current
/// filter — either [category] or, when [favoritesOnly] is set, the favorites
/// view (the chip row is single-select, so the two are mutually exclusive and
/// [category] is reset to `all` while favorites is active); [total] is the
/// server's count for that filter, so [hasMore] can drive a "load more".
/// [search] is a client-side name filter (the backend list endpoint has no
/// text search) applied on top via [visibleItems].
///
/// Free-tier capacity lives in its own [wardrobeCapacityProvider] (it composes
/// the item count with the subscription tier), keeping this controller focused
/// on the grid + mutations.
class WardrobeState {
  const WardrobeState({
    this.loading = false,
    this.settled = false,
    this.loadingMore = false,
    this.items = const [],
    this.total = 0,
    this.error,
    this.category = WardrobeCategoryFilter.all,
    this.favoritesOnly = false,
    this.search = '',
  });

  final bool loading;

  /// A load for the current filter has finished (success or error). Until
  /// then an empty [items] means "not known yet", never "you have nothing" —
  /// the screen shows a spinner instead of flashing the empty state.
  final bool settled;
  final bool loadingMore;
  final List<WardrobeItem> items;
  final int total;
  final ApiException? error;
  final WardrobeCategoryFilter category;
  final bool favoritesOnly;
  final String search;

  bool get hasData => items.isNotEmpty;
  bool get hasMore => items.length < total;

  /// [items] with the client-side name search applied.
  List<WardrobeItem> get visibleItems {
    final q = search.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items.where((i) => i.name.toLowerCase().contains(q)).toList();
  }

  WardrobeState copyWith({
    bool? loading,
    bool? settled,
    bool? loadingMore,
    List<WardrobeItem>? items,
    int? total,
    ApiException? error,
    WardrobeCategoryFilter? category,
    bool? favoritesOnly,
    String? search,
  }) {
    return WardrobeState(
      loading: loading ?? this.loading,
      settled: settled ?? this.settled,
      loadingMore: loadingMore ?? this.loadingMore,
      items: items ?? this.items,
      total: total ?? this.total,
      error: error,
      category: category ?? this.category,
      favoritesOnly: favoritesOnly ?? this.favoritesOnly,
      search: search ?? this.search,
    );
  }
}

class WardrobeController extends StateNotifier<WardrobeState> {
  WardrobeController(
    this._service, {
    this.pendingFastPoll = const Duration(seconds: 4),
    this.pendingSlowPoll = const Duration(seconds: 30),
    this.keepOnPhone = false,
  }) : super(const WardrobeState());

  final WardrobeService _service;

  /// Keep the unfiltered first page on the phone, so the tab opens with it
  /// after a restart (the app's provider turns this on).
  final bool keepOnPhone;
  static const _keptKey = SessionStore.wardrobeCacheKey;
  bool _refreshing = false;

  /// Bumped by every add / edit / delete: a background refresh that started
  /// before one is stale and must not paint over it.
  int _edits = 0;

  void _edited() {
    _allItems = null;
    _edits++;
  }

  static const _pageSize = 50;

  /// Re-reading items whose mannequin shot / cut-out are still being made:
  /// every few seconds at first (they usually land within half a minute),
  /// then slower (a failed try is retried later on the server), and not past
  /// [_pendingGiveUp] — the next load starts the watch again.
  final Duration pendingFastPoll;
  final Duration pendingSlowPoll;
  static const _pendingFastFor = Duration(minutes: 2);
  static const _pendingGiveUp = Duration(minutes: 15);
  Timer? _pendingTimer;
  DateTime? _pendingSince;

  /// The whole unfiltered wardrobe, when one page held all of it. Lets a chip
  /// switch paint its items instantly (filtered locally) while the server
  /// confirms. Dropped on any mutation so a stale piece can't flash back.
  List<WardrobeItem>? _allItems;

  bool _isUnfilteredComplete(WardrobeState s) =>
      s.category == WardrobeCategoryFilter.all &&
      !s.favoritesOnly &&
      s.settled &&
      s.items.length == s.total;

  /// Best local guess for a filter's items, or empty when unknown.
  List<WardrobeItem> _provisional(WardrobeCategoryFilter category, bool favoritesOnly) {
    final all = _isUnfilteredComplete(state) ? state.items : _allItems;
    if (all == null) return const [];
    return all
        .where((i) => favoritesOnly
            ? i.isFavorite
            : category.query == null || i.category == category.query)
        .toList();
  }

  /// Opening the tab. The very first time (nothing kept on the phone) it
  /// loads with a spinner; otherwise the kept grid shows at once and is
  /// refreshed in the background ([refreshQuietly]).
  Future<void> open() async {
    if (state.settled || state.loading) return refreshQuietly();
    if (keepOnPhone) {
      final kept = await _kept();
      // A chip tapped meanwhile has started its own load.
      final untouched = !state.settled &&
          !state.loading &&
          state.category == WardrobeCategoryFilter.all &&
          !state.favoritesOnly;
      if (!mounted || !untouched) return;
      if (kept != null) {
        state = state.copyWith(
          items: kept.items,
          total: kept.total,
          settled: true,
        );
        if (_isUnfilteredComplete(state)) _allItems = state.items;
        return refreshQuietly();
      }
    }
    return load();
  }

  /// Background refresh of the grid on screen: no spinner, and the grid only
  /// changes when its items differ (added, removed, edited, worn, hearted,
  /// photos ready…). Failures keep what's showing.
  Future<void> refreshQuietly() async {
    if (_refreshing || state.loading) return;
    if (!state.settled || (state.error != null && !state.hasData)) {
      return load();
    }
    final category = state.category;
    final favoritesOnly = state.favoritesOnly;
    final edits = _edits;
    _refreshing = true;
    try {
      final result = await _service.getItems(
        category: category.query,
        isFavorite: favoritesOnly ? true : null,
        limit: _pageSize,
        offset: 0,
      );
      final stale = !mounted ||
          edits != _edits ||
          state.loading ||
          state.category != category ||
          state.favoritesOnly != favoritesOnly;
      if (stale) return;
      if (_changed(state, result)) {
        state = state.copyWith(items: result.items, total: result.total);
        if (_isUnfilteredComplete(state)) _allItems = state.items;
      }
      _keep(category, favoritesOnly, result);
      _watchPending();
    } on ApiException {
      // Keep showing what we have.
    } finally {
      _refreshing = false;
    }
  }

  /// Whether [fresh] (a first page) differs from what [s] shows. Pages
  /// loaded past the first stay when the first page is unchanged.
  static bool _changed(WardrobeState s, WardrobeListResult fresh) {
    if (s.total != fresh.total || s.items.length < fresh.items.length) {
      return true;
    }
    String sig(Iterable<WardrobeItem> l) =>
        jsonEncode([for (final i in l) i.toJson()]);
    return sig(s.items.take(fresh.items.length)) != sig(fresh.items);
  }

  Future<WardrobeListResult?> _kept() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_keptKey);
      if (raw == null) return null;
      return WardrobeListResult.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null; // unreadable (e.g. an older shape): load normally
    }
  }

  /// Keeps an unfiltered first page for the next launch.
  void _keep(
    WardrobeCategoryFilter category,
    bool favoritesOnly,
    WardrobeListResult result,
  ) {
    if (!keepOnPhone ||
        category != WardrobeCategoryFilter.all ||
        favoritesOnly) {
      return;
    }
    final raw = jsonEncode({
      'items': [for (final i in result.items) i.toJson()],
      'total': result.total,
    });
    unawaited(
      SharedPreferences.getInstance()
          .then((p) => p.setString(_keptKey, raw))
          .catchError((_) => false),
    );
  }

  /// Loads the first page for the current filter. Keeps the existing items
  /// visible while refreshing so the grid doesn't flash empty. A response for
  /// a filter the user has already left is dropped.
  Future<void> load() async {
    final category = state.category;
    final favoritesOnly = state.favoritesOnly;
    bool stillCurrent() =>
        state.category == category && state.favoritesOnly == favoritesOnly;
    state = state.copyWith(loading: true, error: null);
    try {
      final result = await _service.getItems(
        category: category.query,
        isFavorite: favoritesOnly ? true : null,
        limit: _pageSize,
        offset: 0,
      );
      if (!stillCurrent()) return;
      state = state.copyWith(
        loading: false,
        settled: true,
        items: result.items,
        total: result.total,
      );
      if (_isUnfilteredComplete(state)) _allItems = state.items;
      _keep(category, favoritesOnly, result);
      _pendingSince = null; // a fresh load gets the full watch again
      _watchPending();
    } on ApiException catch (e) {
      if (!stillCurrent()) return;
      state = state.copyWith(loading: false, settled: true, error: e);
    }
  }

  /// Switches the active category chip and reloads from the server (category is
  /// a server-side filter). Leaving the Favorites view always reloads, even
  /// back onto the same category. No-op if already selected.
  Future<void> selectCategory(WardrobeCategoryFilter category) async {
    if (category == state.category && !state.favoritesOnly) return;
    final provisional = _provisional(category, false);
    state = state.copyWith(
      category: category,
      favoritesOnly: false,
      items: provisional,
      total: provisional.length,
      loading: true,
      settled: false,
    );
    await load();
  }

  /// Switches to the Favorites view (server-side `is_favorite` filter) and
  /// reloads. Resets the category to All — the chip row is single-select.
  Future<void> selectFavorites() async {
    if (state.favoritesOnly) return;
    final provisional = _provisional(WardrobeCategoryFilter.all, true);
    state = state.copyWith(
      category: WardrobeCategoryFilter.all,
      favoritesOnly: true,
      items: provisional,
      total: provisional.length,
      loading: true,
      settled: false,
    );
    await load();
  }

  /// Sets the client-side name filter. No network call.
  void setSearch(String query) {
    state = state.copyWith(search: query);
  }

  /// Appends the next page when [WardrobeState.hasMore]. Best-effort: a failure
  /// just clears the spinner (the partial list stays usable).
  Future<void> loadMore() async {
    if (state.loadingMore || !state.hasMore) return;
    state = state.copyWith(loadingMore: true);
    try {
      final result = await _service.getItems(
        category: state.category.query,
        isFavorite: state.favoritesOnly ? true : null,
        limit: _pageSize,
        offset: state.items.length,
      );
      state = state.copyWith(
        loadingMore: false,
        items: [...state.items, ...result.items],
        total: result.total,
      );
      _watchPending();
    } on ApiException {
      state = state.copyWith(loadingMore: false);
    }
  }

  /// Optimistically flips the favorite flag, then persists. When the item is in
  /// the loaded grid it's patched optimistically (and reverted on error); when
  /// it isn't (e.g. opened via deep link), the toggle still persists. Rethrows
  /// for UI feedback.
  Future<void> toggleFavorite(String itemId) async {
    _edited();
    final index = state.items.indexWhere((i) => i.id == itemId);
    final original = index >= 0 ? state.items[index] : null;

    if (original != null) {
      _replaceItem(
        itemId,
        original.copyWith(
          isFavorite: !original.isFavorite,
          favoritedAt: original.isFavorite ? null : DateTime.now(),
        ),
      );
    }
    try {
      final result = await _service.toggleFavorite(itemId);
      if (original != null) {
        // In the Favorites view an unfavorited item no longer matches the
        // filter — drop it once the server confirms (not optimistically, so a
        // failure just reverts the star).
        if (state.favoritesOnly && !result.isFavorite) {
          state = state.copyWith(
            items: state.items.where((i) => i.id != itemId).toList(),
            total: (state.total - 1).clamp(0, 1 << 30),
          );
        } else {
          _replaceItem(
            itemId,
            original.copyWith(
              isFavorite: result.isFavorite,
              favoritedAt: result.favoritedAt,
            ),
          );
        }
      }
    } on ApiException {
      if (original != null) _replaceItem(itemId, original); // revert
      rethrow;
    }
  }

  /// Logs a wear and patches the item's counters in the grid. Returns the
  /// result (incl. `alreadyLoggedToday`) for the caller's toast. Rethrows on
  /// error.
  Future<LogWornResult> logWorn(String itemId) async {
    final result = await _service.logWorn(itemId);
    final index = state.items.indexWhere((i) => i.id == itemId);
    if (index >= 0) {
      _replaceItem(
        itemId,
        state.items[index].copyWith(
          wornCount: result.wornCount,
          lastWorn: result.lastWorn,
          costPerWear: result.costPerWear,
        ),
      );
    }
    return result;
  }

  /// Creates an item, then reloads the grid (so filters/order stay correct).
  /// Rethrows (incl. 429 `limit_reached`) for UI feedback.
  Future<WardrobeItem> createItem(WardrobeItemInput input) async {
    _edited();
    final created = await _service.createItem(input);
    await load();
    return created;
  }

  /// Creates an item from a scan, then attaches the captured photo(s) before
  /// reloading the grid once (so the new card shows its image). Rethrows on
  /// failure (incl. 429); image attach failures propagate too — the item is
  /// already created, so callers should surface a "saved without photo" hint.
  Future<WardrobeItem> createItemWithImages(
    WardrobeItemInput input,
    List<PickedImage> images,
  ) async {
    _edited();
    var created = await _service.createItem(input);
    if (images.isNotEmpty) {
      created = await _service.addImages(created.id, images);
    }
    await load();
    return created;
  }

  /// Creates a batch of items (each with an optional photo). Best-effort and
  /// resilient: it keeps going past an individual item's failure, but stops on
  /// a 429 (cap reached). Reloads once at the end. Returns how many were
  /// created, whether the cap was hit, and the first non-cap error (if any).
  Future<({int created, bool limitReached, ApiException? error})> createBatch(
    List<({WardrobeItemInput input, PickedImage? image})> entries,
  ) async {
    _edited();
    var created = 0;
    var limitReached = false;
    ApiException? error;
    for (final entry in entries) {
      try {
        final item = await _service.createItem(entry.input);
        if (entry.image != null) {
          await _service.addImages(item.id, [entry.image!]);
        }
        created++;
      } on ApiException catch (e) {
        if (e.statusCode == 429) {
          limitReached = true;
          break; // cap hit — no point trying the rest
        }
        error ??= e; // record the first error, skip this one, keep going
      }
    }
    if (created > 0) await load();
    return (created: created, limitReached: limitReached, error: error);
  }

  /// Attaches photos to an existing item and swaps the returned item into the
  /// grid.
  Future<WardrobeItem> addImages(String itemId, List<PickedImage> images) async {
    _edited();
    final updated = await _service.addImages(itemId, images);
    _replaceItem(itemId, updated);
    _pendingSince = null;
    _watchPending();
    return updated;
  }

  /// Applies a partial update and swaps the returned item into the grid.
  Future<WardrobeItem> updateItem(String itemId, WardrobeItemInput input) async {
    _edited();
    final updated = await _service.updateItem(itemId, input);
    _replaceItem(itemId, updated);
    return updated;
  }

  /// Deletes an item and removes it from the grid.
  Future<void> deleteItem(String itemId) async {
    _edited();
    await _service.deleteItem(itemId);
    final remaining = state.items.where((i) => i.id != itemId).toList();
    state = state.copyWith(
      items: remaining,
      total: (state.total - 1).clamp(0, 1 << 30),
    );
  }

  void _replaceItem(String itemId, WardrobeItem item) {
    state = state.copyWith(
      items: [
        for (final i in state.items) i.id == itemId ? item : i,
      ],
    );
  }

  /// Schedules the next re-read of the loaded items whose images are still
  /// being made, unless one is already scheduled, none are pending, or the
  /// watch has run its course.
  void _watchPending() {
    if (_pendingTimer != null) return;
    if (!state.items.any((i) => i.imagesPending)) {
      _pendingSince = null;
      return;
    }
    final since = _pendingSince ??= DateTime.now();
    final watched = DateTime.now().difference(since);
    if (watched >= _pendingGiveUp) return;
    _pendingTimer = Timer(
      watched < _pendingFastFor ? pendingFastPoll : pendingSlowPoll,
      _refreshPending,
    );
  }

  /// Re-reads each pending item, one at a time, and swaps it into the grid —
  /// its card picks up the mannequin shot as soon as it lands.
  Future<void> _refreshPending() async {
    _pendingTimer = null;
    final ids = [
      for (final i in state.items)
        if (i.imagesPending) i.id,
    ];
    for (final id in ids) {
      try {
        final fresh = await _service.getItem(id);
        if (!mounted) return;
        _edited();
        _replaceItem(id, fresh);
      } on ApiException {
        // Deleted meanwhile, or offline: the next round tries again.
      }
    }
    if (mounted) _watchPending();
  }

  @override
  void dispose() {
    _pendingTimer?.cancel();
    super.dispose();
  }
}

final wardrobeControllerProvider =
    StateNotifierProvider<WardrobeController, WardrobeState>((ref) {
  // User-scoped: rebuilt on login/logout so the keep-items-visible refresh
  // never shows the previous account's grid to the next one.
  ref.watch(sessionEpochProvider);
  return WardrobeController(
    ref.read(wardrobeServiceProvider),
    keepOnPhone: true,
  );
});
