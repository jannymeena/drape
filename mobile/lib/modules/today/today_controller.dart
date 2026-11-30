import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/models/api_error.dart';
import '../../shared/providers/analytics_provider.dart';
import '../../shared/providers/network_provider.dart';
import '../../shared/providers/session_epoch.dart';
import '../../shared/services/analytics/analytics_events.dart';
import '../../shared/services/analytics/analytics_service.dart';
import '../../shared/services/dashboard_cache.dart';
import '../../shared/services/location_service.dart';
import 'models/log_outfit_result.dart';
import 'models/outfit.dart';
import 'models/today_dashboard.dart';
import 'models/usage.dart';
import 'today_service.dart';

/// State for the Today dashboard.
///
/// The dashboard now loads in two stages so the shell paints instantly:
///   1. [dashboard] is the read-only *frame* (greeting, weather, banners, plus
///      any outfits already generated today). [frameLoading]/[frameError] track
///      that fetch.
///   2. Today's looks for the day's plan are styled in one call (0-3 looks;
///      1 in starter mode). [styling] is true while it's in flight (a
///      skeleton card shows, and it doubles as the double-fire guard);
///      [stylingError] is what stopped it (a retry card shows). The looks
///      land in [dashboard].outfits.
///
/// [usage] backs the weekly-limit banner and is best-effort. [regeneratingIds]/
/// [loggingIds] track per-card actions in flight (regenerate / log).
class TodayState {
  const TodayState({
    this.frameLoading = false,
    this.dashboard,
    this.usage,
    this.frameError,
    this.styling = false,
    this.stylingError,
    this.shop,
    this.regeneratingIds = const {},
    this.loggingIds = const {},
  });

  final bool frameLoading;
  final TodayDashboard? dashboard;
  final CurrentWeekUsage? usage;
  final ApiException? frameError;
  final bool styling;
  final ApiException? stylingError;

  /// Today's "Shop the look" (best-effort; null until loaded or on error).
  final TodayShop? shop;
  final Set<String> regeneratingIds;
  final Set<String> loggingIds;

  bool get hasData => dashboard != null;

  /// Whether the day's looks are still being styled (drives the progress
  /// copy).
  bool get isGenerating => styling;

  TodayState copyWith({
    bool? frameLoading,
    TodayDashboard? dashboard,
    CurrentWeekUsage? usage,
    bool? styling,
    ApiException? Function()? stylingError,
    TodayShop? shop,
    Set<String>? regeneratingIds,
    Set<String>? loggingIds,
  }) {
    return TodayState(
      frameLoading: frameLoading ?? this.frameLoading,
      dashboard: dashboard ?? this.dashboard,
      usage: usage ?? this.usage,
      frameError: frameError,
      styling: styling ?? this.styling,
      stylingError:
          stylingError != null ? stylingError() : this.stylingError,
      shop: shop ?? this.shop,
      regeneratingIds: regeneratingIds ?? this.regeneratingIds,
      loggingIds: loggingIds ?? this.loggingIds,
    );
  }
}

class TodayController extends StateNotifier<TodayState> {
  TodayController(this._service, this._cache, this._analytics)
      : super(const TodayState());

  final TodayService _service;
  final DashboardCache _cache;
  final AnalyticsService _analytics;

  /// Device coords from the most recent [loadFrame], reused so the day's
  /// styling personalizes weather the same way the frame did.
  DeviceCoords? _coords;

  /// When the last frame (and so the weather chip) was loaded successfully.
  DateTime? _frameLoadedAt;

  /// Matches the backend weather cache window — reloading sooner can't bring
  /// newer weather.
  static const frameStaleAfter = Duration(minutes: 15);

  /// Loads the read-only frame (fast) and weekly usage (best-effort), then
  /// asks for the day's looks if they aren't styled yet. Keeps any previously loaded
  /// dashboard visible while refreshing (stale-while-revalidate), and never
  /// leaves [frameLoading] stuck — every exit clears it.
  Future<void> loadFrame() async {
    // Stale-while-revalidate: paint last-known outfits instantly on cold start.
    // Display-only — we never style from the cached frame; the fresh frame
    // below is authoritative for what still needs styling.
    if (state.dashboard == null) {
      final cached = await _cache.load();
      if (cached != null && state.dashboard == null) {
        state = state.copyWith(dashboard: cached);
      }
    }

    state = TodayState(
      frameLoading: true,
      dashboard: state.dashboard,
      usage: state.usage,
      styling: state.styling,
      stylingError: state.stylingError,
      shop: state.shop,
      regeneratingIds: state.regeneratingIds,
      loggingIds: state.loggingIds,
    );

    // Best-effort device location; null falls back to the backend default.
    final coords = await currentDeviceCoords();
    _coords = coords;

    final Future<CurrentWeekUsage?> usageFuture = _service
        .getCurrentWeekUsage()
        .then<CurrentWeekUsage?>((u) => u)
        .catchError((_) => null);

    final TodayDashboard frame;
    try {
      frame = await _service.getFrame(lat: coords?.lat, lon: coords?.lon);
    } on ApiException catch (e) {
      _setFrameError(e, await usageFuture);
      return;
    } catch (_) {
      _setFrameError(
        const ApiException(
          code: 'error',
          message:
              'Something went wrong loading your dashboard. Please try again.',
        ),
        await usageFuture,
      );
      return;
    }

    final usage = await usageFuture;
    // Ask unless already in flight (guards rapid pull-to-refresh). A
    // previous failure is retried: the fresh frame still needs styling.
    final fire = frame.needsStyling && !state.styling;

    _frameLoadedAt = DateTime.now();
    state = TodayState(
      dashboard: frame,
      usage: usage,
      styling: frame.needsStyling,
      shop: state.shop,
      regeneratingIds: state.regeneratingIds,
      loggingIds: state.loggingIds,
    );
    _persist();

    if (fire) unawaited(_style());
    unawaited(_loadShop());
  }

  /// Loads Today's "Shop the look" — after the frame, and again once the
  /// day's looks are styled (they decide what's missing). Best-effort: a
  /// failure keeps whatever was shown.
  Future<void> _loadShop() async {
    final epoch = _planEpoch;
    try {
      final shop = await _service.getShop(lat: _coords?.lat, lon: _coords?.lon);
      if (epoch == _planEpoch) state = state.copyWith(shop: shop);
    } catch (_) {
      // Best-effort; the section keeps its last picks (or stays hidden).
    }
  }

  /// Called when the app returns to the foreground: reloads the frame if it's
  /// older than [frameStaleAfter], so a long-open app doesn't show hours-old
  /// weather. No polling while the screen just sits there.
  Future<void> refreshIfStale() async {
    final loadedAt = _frameLoadedAt;
    if (loadedAt == null || state.frameLoading) return;
    if (DateTime.now().difference(loadedAt) < frameStaleAfter) return;
    await loadFrame();
  }

  /// Persists the current dashboard (frame + filled outfits) for the next cold
  /// start. Best-effort — failures are swallowed by [DashboardCache].
  void _persist() {
    final dashboard = state.dashboard;
    if (dashboard != null) unawaited(_cache.save(dashboard));
  }

  void _setFrameError(ApiException error, CurrentWeekUsage? usage) {
    state = TodayState(
      frameError: error,
      dashboard: state.dashboard,
      usage: usage ?? state.usage,
      styling: state.styling,
      stylingError: state.stylingError,
      shop: state.shop,
      regeneratingIds: state.regeneratingIds,
      loggingIds: state.loggingIds,
    );
  }

  /// Styles the day's looks (one call) and folds them into the dashboard. A
  /// failure shows a retry card; the rest of the dashboard is untouched. A
  /// result for an older plan (see [planChanged]) is dropped.
  Future<void> _style() async {
    final epoch = _planEpoch;
    try {
      final looks = await _service.styleToday(
        lat: _coords?.lat,
        lon: _coords?.lon,
      );
      if (epoch != _planEpoch) return;
      final dashboard = state.dashboard;
      if (dashboard == null) return;
      final outfits = [...looks.outfits]..sort(_bySlot);
      state = state.copyWith(
        dashboard: dashboard.copyWith(
          outfits: outfits,
          needsStyling: false,
          wardrobeReady: outfits.isNotEmpty,
          missingRoles: looks.missingRoles,
        ),
        styling: false,
        stylingError: () => null,
      );
      _persist();
      unawaited(_loadShop());
    } on ApiException catch (e) {
      if (epoch == _planEpoch) _markStylingFailed(e);
    } catch (_) {
      if (epoch == _planEpoch) {
        _markStylingFailed(
          const ApiException(
            code: 'error',
            message: 'Could not style today\'s looks. Tap to try again.',
          ),
        );
      }
    }
  }

  static int _bySlot(Outfit a, Outfit b) =>
      (a.slot ?? 99).compareTo(b.slot ?? 99);

  void _markStylingFailed(ApiException error) {
    state = state.copyWith(styling: false, stylingError: () => error);
  }

  /// Asks again after a failure — the retry card. No-op while styling.
  Future<void> retryStyling() async {
    if (state.styling) return;
    state = state.copyWith(styling: true, stylingError: () => null);
    await _style();
  }

  /// Bumped when today's plan changes, so a styling still in flight for the
  /// old plan doesn't land on the new one.
  int _planEpoch = 0;

  /// Today's plan was saved or cleared (Plan a day): the looks shown — and
  /// any still styling or failed — were for the old plan. Forget them and
  /// reload the frame, which styles the new plan.
  Future<void> planChanged() {
    _planEpoch++;
    state = TodayState(
      dashboard: state.dashboard,
      usage: state.usage,
      shop: state.shop,
      regeneratingIds: state.regeneratingIds,
      loggingIds: state.loggingIds,
    );
    return loadFrame();
  }

  /// Regenerates one outfit in place. The backend returns a *new* outfit row
  /// (different id, different items) for the same occasion, so we swap it into
  /// the old card's slot. Throws [ApiException] (incl. 429 `limit_reached`) to
  /// the caller for UI feedback; the spinner always clears via `finally`.
  Future<void> regenerate(String outfitId, {OutfitChanges? changes}) async {
    _markBusy(regenerating: outfitId, busy: true);
    try {
      final fresh = await _service.regenerateOutfit(outfitId, changes: changes);
      _replaceOutfit(outfitId, fresh);
      _analytics.capture(
        AnalyticsEvents.outfitRegenerated,
        {'occasion': fresh.occasion},
      );
      // A regenerate consumed an outfit credit — refresh the banner counters.
      unawaited(_refreshUsage());
    } finally {
      _markBusy(regenerating: outfitId, busy: false);
    }
  }

  /// Logs an outfit as worn today. Returns the server-authored toast + streak
  /// for the caller to surface. Optimistically marks the card logged on
  /// success. Throws [ApiException] for UI feedback; spinner clears via
  /// `finally`.
  Future<LogOutfitResult> logWorn(String outfitId) async {
    _markBusy(logging: outfitId, busy: true);
    try {
      final result = await _service.logOutfitWorn(outfitId);
      _patchOutfit(
        outfitId,
        (o) => o.copyWith(
          isLogged: true,
          loggedAt: result.loggedAt,
          wornCount: o.wornCount + 1,
        ),
      );
      _analytics.capture(AnalyticsEvents.outfitLogged);
      return result;
    } finally {
      _markBusy(logging: outfitId, busy: false);
    }
  }

  /// Toggles the outfit's favorite flag. Optimistic — flips the heart
  /// immediately and reverts if the request fails.
  Future<void> toggleFavorite(String outfitId) async {
    final current = state.dashboard?.outfits
        .where((o) => o.id == outfitId)
        .firstOrNull
        ?.isFavorite;
    if (current == null) {
      // Not one of today's cards (e.g. an older outfit): nothing to patch
      // locally, but the toggle must still reach the server.
      await _service.toggleFavorite(outfitId);
      return;
    }
    _patchOutfit(outfitId, (o) => o.copyWith(isFavorite: !current));
    try {
      final server = await _service.toggleFavorite(outfitId);
      _patchOutfit(outfitId, (o) => o.copyWith(isFavorite: server));
    } on ApiException {
      _patchOutfit(outfitId, (o) => o.copyWith(isFavorite: current)); // revert
      rethrow;
    }
  }

  /// Applies wardrobe item swaps to an outfit and folds the new lineup +
  /// recomputed score back into the card. Throws [ApiException] (429
  /// `limit_reached` / 400 `invalid_swap`) for the caller to surface.
  Future<void> mixAndMatch(
    String outfitId,
    List<({String? oldItemId, String? newItemId})> swaps,
  ) async {
    final result = await _service.mixAndMatch(outfitId, swaps);
    _patchOutfit(
      outfitId,
      (o) => o.copyWith(items: result.items, compatibilityScore: result.score),
    );
    _analytics.capture(
      AnalyticsEvents.mixAndMatchSaved,
      {'swaps': swaps.length},
    );
    // A mix consumes a `mix_and_match` credit — refresh the banner counters.
    unawaited(_refreshUsage());
  }

  // --- internals -----------------------------------------------------------

  void _markBusy({String? regenerating, String? logging, required bool busy}) {
    var regenSet = state.regeneratingIds;
    var logSet = state.loggingIds;
    if (regenerating != null) {
      regenSet = {...regenSet};
      busy ? regenSet.add(regenerating) : regenSet.remove(regenerating);
    }
    if (logging != null) {
      logSet = {...logSet};
      busy ? logSet.add(logging) : logSet.remove(logging);
    }
    state = state.copyWith(regeneratingIds: regenSet, loggingIds: logSet);
  }

  void _replaceOutfit(String oldId, Outfit fresh) {
    _patchOutfitList((o) => o.id == oldId ? fresh : o);
  }

  void _patchOutfit(String id, Outfit Function(Outfit) update) {
    _patchOutfitList((o) => o.id == id ? update(o) : o);
  }

  void _patchOutfitList(Outfit Function(Outfit) map) {
    final dashboard = state.dashboard;
    if (dashboard == null) return;
    final outfits = dashboard.outfits.map(map).toList();
    state = state.copyWith(dashboard: dashboard.copyWith(outfits: outfits));
  }

  Future<void> _refreshUsage() async {
    try {
      final usage = await _service.getCurrentWeekUsage();
      state = state.copyWith(usage: usage);
    } on ApiException {
      // Best-effort; the stale banner is fine until the next full load.
    }
  }
}

final todayControllerProvider =
    StateNotifierProvider<TodayController, TodayState>((ref) {
  // User-scoped: rebuilt on login/logout so stale-while-revalidate never
  // paints the previous account's dashboard for the next one.
  ref.watch(sessionEpochProvider);
  return TodayController(
    ref.read(todayServiceProvider),
    ref.read(dashboardCacheProvider),
    ref.read(analyticsProvider),
  );
});
