import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/models/api_error.dart';
import '../../shared/providers/network_provider.dart';
import '../../shared/providers/session_epoch.dart';
import 'models/shop.dart';

/// Backend `/shop/*` endpoints: feed and wishlist. (The chat, Buy or Skip
/// and the Gap Analyzer are the Stylist's — stylist_service.dart.)
class ShopService {
  ShopService(this._dio);

  final Dio _dio;

  /// `GET /shop/wishlist`.
  Future<List<WishlistEntry>> getWishlist() async {
    try {
      final r = await _dio.get<Map<String, dynamic>>('/shop/wishlist');
      return (r.data!['items'] as List<dynamic>)
          .map((e) => WishlistEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `POST /shop/wishlist` — idempotent; returns the refreshed list.
  Future<List<WishlistEntry>> addToWishlist(String productId) async {
    try {
      final r = await _dio.post<Map<String, dynamic>>(
        '/shop/wishlist',
        data: {'product_id': productId},
      );
      return (r.data!['items'] as List<dynamic>)
          .map((e) => WishlistEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `DELETE /shop/wishlist/{productId}`.
  Future<void> removeFromWishlist(String productId) async {
    try {
      await _dio.delete<void>('/shop/wishlist/$productId');
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}

final shopServiceProvider = Provider<ShopService>((ref) {
  // User-scoped: the cached feed is filtered to the user's genders.
  ref.watch(sessionEpochProvider);
  return ShopService(ref.read(dioProvider));
});

final wishlistProvider =
    FutureProvider.autoDispose<List<WishlistEntry>>((ref) {
  return ref.read(shopServiceProvider).getWishlist();
});

