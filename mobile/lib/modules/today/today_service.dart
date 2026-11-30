import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/models/api_error.dart';
import '../../shared/providers/network_provider.dart';
import 'models/log_outfit_result.dart';
import 'models/day_plan.dart';
import 'models/outfit.dart';
import 'models/outfit_history.dart';
import 'models/outfit_reasoning.dart';
import 'models/today_dashboard.dart';
import 'models/usage.dart';

/// Talks to the backend Today / outfits / usage endpoints. Like the other
/// services, every [DioException] becomes a typed [ApiException]; the bearer is
/// attached by the auth interceptor.
///
/// Sub-phase 1 covers the read path (dashboard + weekly usage). Sub-phase 2
/// adds the outfit actions (regenerate / log-as-worn). Sub-phase 3 adds the
/// read-only history + reasoning detail + mix-and-match swaps.
/// "Update this outfit" — what to change when regenerating.
class OutfitChanges {
  const OutfitChanges({
    this.reasons = const [],
    this.note,
    this.keepItemIds = const [],
    this.notForMe = false,
  });

  /// Backend reason names (`too_formal`, `wore_recently`, …), up to 3.
  final List<String> reasons;

  /// The "Other" text.
  final String? note;
  final List<String> keepItemIds;

  /// Never suggest the old look again.
  final bool notForMe;

  Map<String, dynamic> toJson() => {
    'reasons': reasons,
    if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
    'keep_item_ids': keepItemIds,
    'not_for_me': notForMe,
  };
}

class TodayService {
  TodayService(this._dio);

  final Dio _dio;

  /// `GET /today/dashboard` — composite home payload. The backend lazily
  /// generates the day's outfits via the AI provider if none exist yet, so this
  /// call can take a few seconds on first load. May 400 (`no_wardrobe`) for a
  /// user with no items.
  /// `GET /today/dashboard` — read-only frame: the shell + any outfits already
  /// generated today + the occasions still pending (`pending_occasions`). No AI
  /// runs here, so it returns fast; outfit cards are filled in afterwards via
  /// [generateOccasion].
  Future<TodayDashboard> getFrame({double? lat, double? lon}) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/today/dashboard',
        queryParameters: {
          'lat': ?lat,
          'lon': ?lon,
        },
      );
      return TodayDashboard.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } catch (_) {
      // A non-Dio failure (e.g. a `fromJson` type error on an unexpected
      // payload) must not escape untyped — that would leave the dashboard's
      // loading state stuck forever. Surface it as a typed, retryable error.
      throw const ApiException(
        code: 'parse_error',
        message: 'Could not read your dashboard. Please try again.',
      );
    }
  }

  /// Deprecated alias for [getFrame], kept briefly so existing callers/tests
  /// keep compiling. Prefer [getFrame].
  Future<TodayDashboard> getDashboard({double? lat, double? lon}) =>
      getFrame(lat: lat, lon: lon);

  /// `POST /today/outfits` — styles today's plan in ONE call: 0-3 looks
  /// (1 in starter mode), or none with what's missing. Free (not usage
  /// limited) and idempotent server-side once styled. 400 without a plan
  /// for today; can 502 (`ai_call_failed`) if the AI provider hard-fails.
  Future<TodayLooks> styleToday({double? lat, double? lon}) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/today/outfits',
        data: {
          'lat': ?lat,
          'lon': ?lon,
        },
      );
      return TodayLooks.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } catch (_) {
      throw const ApiException(
        code: 'parse_error',
        message: 'Could not read today\'s outfits. Please try again.',
      );
    }
  }

  /// `GET /today/shop` — Today's "Shop the look": up to three products for
  /// the day (the starter look, what's missing, then pieces for today's
  /// weather or occasion) and why. No AI call.
  Future<TodayShop> getShop({double? lat, double? lon}) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/today/shop',
        queryParameters: {'lat': ?lat, 'lon': ?lon},
      );
      return TodayShop.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } catch (_) {
      throw const ApiException(
        code: 'parse_error',
        message: 'Could not read today\'s shop picks.',
      );
    }
  }

  /// `GET /usage/current-week` — weekly free-tier counters for the usage banner.
  /// `POST /today/banners/{banner}/dismiss` — hides a dashboard banner for
  /// 7 days server-side (`starter_wardrobe` | `incomplete_profile`).
  Future<void> dismissBanner(String banner) async {
    try {
      await _dio.post<Map<String, dynamic>>('/today/banners/$banner/dismiss');
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<CurrentWeekUsage> getCurrentWeekUsage() async {
    try {
      final response =
          await _dio.get<Map<String, dynamic>>('/usage/current-week');
      return CurrentWeekUsage.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `POST /outfits/{id}/regenerate` — AI-generates a fresh outfit (a new row,
  /// different items) for the same occasion. Counts against the weekly outfit
  /// limit, so this can throw `ApiException(code: 'limit_reached', 429)`; it can
  /// also 502 if the AI provider fails (`ai_call_failed` / `parse_failed`).
  ///
  /// Change it's "Update this outfit" passes [changes]: the reasons (wire
  /// names), the "Other" note, the pieces to keep and "Not for me".
  Future<Outfit> regenerateOutfit(
    String outfitId, {
    OutfitChanges? changes,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/outfits/$outfitId/regenerate',
        data: changes?.toJson(),
      );
      return Outfit.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `POST /outfits/{id}/log` — marks the outfit worn today. Returns the
  /// server-authored toast + streak counters (not the outfit), and is *not*
  /// usage-limited. Idempotent server-side for a second log on the same day.
  Future<LogOutfitResult> logOutfitWorn(String outfitId) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/outfits/$outfitId/log',
      );
      return LogOutfitResult.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `POST /outfits/{id}/toggle-favorite` — flips the outfit's favorite flag.
  /// Returns the new state. Not usage-limited.
  /// `POST /outfits/log-past` — History's "Add what you wore": the pieces
  /// worn on a past [day] become that day's logged outfit.
  Future<void> logPastOutfit(DateTime day, List<String> itemIds) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '/outfits/log-past',
        data: {'date': apiDate(day), 'item_ids': itemIds},
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `GET /outfits/favorites` — every hearted outfit, any day, the most
  /// recently hearted first.
  Future<List<Outfit>> getFavouriteOutfits() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/outfits/favorites',
      );
      return [
        for (final o in (response.data!['outfits'] as List<dynamic>))
          Outfit.fromJson(o as Map<String, dynamic>),
      ];
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<bool> toggleFavorite(String outfitId) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/outfits/$outfitId/toggle-favorite',
      );
      return response.data!['is_favorite'] as bool;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `POST /outfits/{id}/mix-and-match` — applies `{old→new}` item swaps and
  /// returns the new lineup + recomputed compatibility (deterministic, no AI
  /// call). Counts against the weekly `mix_and_match` limit (429
  /// `limit_reached`); a swap referencing an item not owned / not in the outfit
  /// 400s (`invalid_swap`).
  Future<({List<OutfitItem> items, int score})> mixAndMatch(
    String outfitId,
    List<({String? oldItemId, String? newItemId})> swaps,
  ) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/outfits/$outfitId/mix-and-match',
        data: {
          'swapped_items': [
            for (final s in swaps)
              {
                if (s.oldItemId != null) 'old_item_id': s.oldItemId,
                if (s.newItemId != null) 'new_item_id': s.newItemId,
              },
          ],
        },
      );
      final data = response.data!;
      final items = (data['items'] as List<dynamic>)
          .map((e) => OutfitItem.fromJson(e as Map<String, dynamic>))
          .toList();
      return (items: items, score: data['compatibility_score'] as int);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `GET /outfits/history` — logged outfits (newest first) for the history
  /// screen, plus the streak summary. [filter] is one of the backend
  /// `HistoryFilter` literals (`this_week` / `this_month` / `last_3_months` /
  /// `all`).
  Future<OutfitHistory> getHistory({String filter = 'all'}) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/outfits/history',
        queryParameters: {'filter': filter},
      );
      return OutfitHistory.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `GET /outfits/{id}/reasoning` — the long-form "why this works" narrative,
  /// per-item rationales, and the compatibility band for one outfit. 404s
  /// (`not_found`) if the outfit isn't owned by the caller.
  Future<OutfitReasoning> getReasoning(String outfitId) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/outfits/$outfitId/reasoning',
      );
      return OutfitReasoning.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}

final todayServiceProvider = Provider<TodayService>((ref) {
  return TodayService(ref.read(dioProvider));
});

/// History + reasoning are read-once flows (no mutation), so a
/// [FutureProvider.family] is a better fit than the mutable [TodayController]:
/// it gives loading/error/data via [AsyncValue] for free, and switching the
/// history filter or opening a different outfit just watches a different key.

/// Keyed by the `HistoryFilter` literal (`this_week` / `all` / …).
final outfitHistoryProvider =
    FutureProvider.family<OutfitHistory, String>((ref, filter) {
  return ref.read(todayServiceProvider).getHistory(filter: filter);
});

/// Keyed by outfit id.
final outfitReasoningProvider =
    FutureProvider.family<OutfitReasoning, String>((ref, outfitId) {
  return ref.read(todayServiceProvider).getReasoning(outfitId);
});
