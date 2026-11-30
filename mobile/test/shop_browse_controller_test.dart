import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/shop/shop_browse_controller.dart';
import 'package:mobile/shared/providers/network_provider.dart';
import 'package:mobile/shared/services/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _product(
  String id, {
  int price = 2400,
  bool heart = false,
}) => {
  'id': id,
  'name': 'Piece $id',
  'brand': 'boohoo',
  'category': 'tops',
  'price_cents': price,
  'currency': 'USD',
  'image_url': '',
  'product_url': '',
  'retailer': 'boohoo',
  'color_name': null,
  'sizes': <String>[],
  'original_price_cents': null,
  'match': 80,
  'reason': null,
  'wishlisted': heart,
};

Map<String, dynamic> _browse({
  List<String> results = const ['a', 'b'],
  List<String> forYou = const ['x'],
  int total = 144,
  int price = 2400,
}) => {
  'results': [for (final id in results) _product(id, price: price)],
  'total': total,
  'filters_active': 0,
  'gap': null,
  'for_you': [for (final id in forYou) _product(id)],
  'deals': const [],
  'popular': const [],
  'colour_facets': const <String>[],
  'my_sizes': const <String, String>{},
};

/// Answers `/shop/browse` with [body] — held until [gate] completes, if set —
/// and counts the calls.
class _Server implements HttpClientAdapter {
  Map<String, dynamic> body = _browse();
  Completer<void>? gate;
  int browseCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object data;
    if (options.path == '/shop/browse') {
      browseCalls++;
      await gate?.future;
      data = body;
    } else {
      data = {'items': const []}; // /shop/wishlist
    }
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ProviderContainer _container(_Server server) {
  final dio = Dio()..httpClientAdapter = server;
  final c = ProviderContainer(overrides: [dioProvider.overrideWithValue(dio)]);
  addTearDown(c.dispose);
  return c;
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  test(
    'first visit ever: spinner, then the fetched catalogue, kept for next time',
    () async {
      SharedPreferences.setMockInitialValues({});
      final server = _Server()..gate = Completer<void>();
      final c = _container(server);

      expect(c.read(shopBrowseProvider).loading, isTrue);
      await _settle();
      expect(c.read(shopBrowseProvider).browse, isNull); // still fetching

      server.gate!.complete();
      await _settle();
      final s = c.read(shopBrowseProvider);
      expect(s.loading, isFalse);
      expect(s.browse!.results.map((p) => p.id), ['a', 'b']);

      final prefs = await SharedPreferences.getInstance();
      final kept = jsonDecode(
        prefs.getString(SessionStore.shopBrowseCacheKey)!,
      );
      expect(kept['total'], 144); // the real total, so Load more still works
    },
  );

  test(
    'later visits: the kept catalogue at once; unchanged → screen untouched',
    () async {
      SharedPreferences.setMockInitialValues({
        SessionStore.shopBrowseCacheKey: jsonEncode(_browse()),
      });
      final server = _Server()..gate = Completer<void>();
      final c = _container(server);
      var updates = 0;
      c.listen(shopBrowseProvider, (_, _) => updates++);

      await _settle();
      final shown = c.read(shopBrowseProvider);
      expect(shown.loading, isFalse); // no spinner
      expect(shown.browse!.forYou.map((p) => p.id), ['x']);
      expect(server.browseCalls, 1); // refreshing in the background
      final before = updates;

      server.gate!.complete(); // same items come back
      await _settle();
      expect(updates, before);
      expect(identical(c.read(shopBrowseProvider), shown), isTrue);
    },
  );

  test(
    'later visits: changed For you or Curated essentials replace the screen',
    () async {
      for (final changed in [
        _browse(forYou: const ['x', 'y']), // For you gained one
        _browse(results: const ['b', 'a']), // Curated essentials reordered
        _browse(price: 1900), // repriced
        _browse(total: 150), // more in the catalogue
      ]) {
        SharedPreferences.setMockInitialValues({
          SessionStore.shopBrowseCacheKey: jsonEncode(_browse()),
        });
        final server = _Server()..body = changed;
        final c = _container(server);
        c.read(shopBrowseProvider);
        await _settle();
        final b = c.read(shopBrowseProvider).browse!;
        expect(b.forYou.length, (changed['for_you'] as List).length);
        expect(b.results.first.id, (changed['results'] as List).first['id']);
        expect(
          b.results.first.priceCents,
          (changed['results'] as List).first['price_cents'],
        );
        expect(b.total, changed['total']);
      }
    },
  );

  test(
    'returning to the tab refreshes quietly; no change → no rebuild',
    () async {
      SharedPreferences.setMockInitialValues({});
      final server = _Server();
      final c = _container(server);
      c.read(shopBrowseProvider);
      await _settle();
      var updates = 0;
      c.listen(shopBrowseProvider, (_, _) => updates++);

      await c.read(shopBrowseProvider.notifier).refreshQuietly();
      expect(server.browseCalls, 2);
      expect(updates, 0);

      server.body = _browse(forYou: const ['z']);
      await c.read(shopBrowseProvider.notifier).refreshQuietly();
      expect(updates, 1);
      expect(c.read(shopBrowseProvider).browse!.forYou.single.id, 'z');
      expect(c.read(shopBrowseProvider).loading, isFalse); // never a spinner
    },
  );

  test('signing out drops the kept catalogue and saved items', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.shopBrowseCacheKey: '{}',
      SessionStore.shopSavedCacheKey: '[]',
    });
    await SessionStore.clear();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SessionStore.shopBrowseCacheKey), isNull);
    expect(prefs.getString(SessionStore.shopSavedCacheKey), isNull);
  });

  test('a change in what the filters offer (on sale) also updates', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.shopBrowseCacheKey: jsonEncode(_browse()),
    });
    final server = _Server()..body = {..._browse(), 'sale_available': false};
    final c = _container(server);
    c.read(shopBrowseProvider);
    await _settle();
    expect(c.read(shopBrowseProvider).browse!.saleAvailable, isFalse);
  });
}
