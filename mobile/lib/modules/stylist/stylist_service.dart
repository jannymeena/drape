import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/models/api_error.dart';
import '../../shared/providers/network_provider.dart';
import '../../shared/providers/session_epoch.dart';
import '../wardrobe/image_pick.dart';
import '../wardrobe/wardrobe_service.dart';
import 'models/stylist.dart';

/// Backend `/stylist/*`: home, chat, Buy or Skip, Gap Analyzer. 429s carry
/// the paywall `plans` payload ([ApiException.statusCode] == 429).
class StylistService {
  StylistService(this._dio);

  final Dio _dio;

  Future<T> _call<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<StylistHome> home() => _call(() async {
    final r = await _dio.get<Map<String, dynamic>>('/stylist/home');
    return StylistHome.fromJson(r.data!);
  });

  /// One chat turn (multipart: the question can carry a photo). [lat]/[lon]
  /// let the stylist dress for the weather.
  Future<ChatConversation> ask(
    String question, {
    String? conversationId,
    PickedImage? photo,
    double? lat,
    double? lon,
  }) => _call(() async {
    final form = FormData.fromMap({
      'question': question,
      'conversation_id': ?conversationId,
      'lat': ?lat,
      'lon': ?lon,
      if (photo != null)
        'photo': MultipartFile.fromBytes(
          photo.bytes,
          filename: photo.filename,
          contentType: DioMediaType.parse(photo.mimeType),
        ),
    });
    final r = await _dio.post<Map<String, dynamic>>(
      '/stylist/chat',
      data: form,
      // An answer with outfits can take a while to write.
      options: Options(receiveTimeout: const Duration(seconds: 90)),
    );
    return ChatConversation.fromJson(r.data!);
  });

  Future<ChatConversation> conversation(String id) => _call(() async {
    final r = await _dio.get<Map<String, dynamic>>('/stylist/chat/$id');
    return ChatConversation.fromJson(r.data!);
  });

  Future<List<ChatConversation>> history() => _call(() async {
    final r = await _dio.get<Map<String, dynamic>>('/stylist/chat/history');
    return [
      for (final c in (r.data!['conversations'] as List))
        ChatConversation.fromJson((c as Map).cast<String, dynamic>()),
    ];
  });

  Future<void> feedback(String conversationId, int index, String? value) =>
      _call(() async {
        await _dio.put<void>(
          '/stylist/chat/$conversationId/messages/$index/feedback',
          data: {'value': value},
        );
      });

  /// "Wear This": logs the outfit as worn today. Returns its outfit id.
  Future<String> wear(String conversationId, int index, int outfit) =>
      _call(() async {
        final r = await _dio.post<Map<String, dynamic>>(
          '/stylist/chat/$conversationId/messages/$index/outfits/$outfit/wear',
        );
        return r.data!['outfit_id'] as String;
      });

  /// Save ↔ unsave to favourites. Returns (outfit id, saved).
  Future<(String, bool)> save(String conversationId, int index, int outfit) =>
      _call(() async {
        final r = await _dio.post<Map<String, dynamic>>(
          '/stylist/chat/$conversationId/messages/$index/outfits/$outfit/save',
        );
        return (r.data!['outfit_id'] as String, r.data!['saved'] as bool);
      });

  Future<BuyCheck> buyCheckPhoto(PickedImage image, {String? productName}) =>
      _call(() async {
        final form = FormData.fromMap({
          'file': MultipartFile.fromBytes(
            image.bytes,
            filename: image.filename,
            contentType: DioMediaType.parse(image.mimeType),
          ),
          'product_name': ?productName,
        });
        final r = await _dio.post<Map<String, dynamic>>(
          '/stylist/buy-check',
          data: form,
          options: Options(receiveTimeout: const Duration(seconds: 60)),
        );
        return BuyCheck.fromJson(r.data!);
      });

  /// Reads the product page, then judges it. A page that can't be read is a
  /// 422 whose [ApiException.code] is blocked | unreadable | no_image |
  /// invalid_url — no check used.
  Future<BuyCheck> buyCheckLink(String url) => _call(() async {
    final r = await _dio.post<Map<String, dynamic>>(
      '/stylist/buy-check/link',
      data: {'url': url},
      options: Options(receiveTimeout: const Duration(seconds: 60)),
    );
    return BuyCheck.fromJson(r.data!);
  });

  Future<BuyCheckHistory> buyCheckHistory() => _call(() async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/stylist/buy-check/history',
    );
    return BuyCheckHistory.fromJson(r.data!);
  });

  Future<GapAnalyzer> gapAnalyzer() => _call(() async {
    final r = await _dio.get<Map<String, dynamic>>('/stylist/gap-analyzer');
    return GapAnalyzer.fromJson(r.data!);
  });
}

final stylistServiceProvider = Provider<StylistService>((ref) {
  ref.watch(sessionEpochProvider);
  return StylistService(ref.read(dioProvider));
});

final stylistHomeProvider = FutureProvider.autoDispose<StylistHome>((ref) {
  // What the stylist "knows" follows the wardrobe.
  refetchOnWardrobeCountChange(ref);
  return ref.read(stylistServiceProvider).home();
});

final chatHistoryProvider = FutureProvider.autoDispose<List<ChatConversation>>((
  ref,
) {
  return ref.read(stylistServiceProvider).history();
});

final buyCheckHistoryProvider = FutureProvider.autoDispose<BuyCheckHistory>((
  ref,
) {
  return ref.read(stylistServiceProvider).buyCheckHistory();
});

/// Re-reads when the wardrobe's size changes (every add/remove flow
/// refreshes [wardrobeCapacityProvider]) — Today's "Fill a gap" reads it too.
final gapAnalyzerProvider = FutureProvider.autoDispose<GapAnalyzer>((ref) {
  refetchOnWardrobeCountChange(ref);
  return ref.read(stylistServiceProvider).gapAnalyzer();
});
