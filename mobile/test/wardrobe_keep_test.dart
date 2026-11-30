import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_item.dart';
import 'package:mobile/modules/wardrobe/wardrobe_controller.dart';
import 'package:mobile/modules/wardrobe/wardrobe_service.dart';
import 'package:mobile/shared/services/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

WardrobeItem _item(String id, {int worn = 0, bool fav = false}) => WardrobeItem(
  id: id,
  name: 'Piece $id',
  category: 'tops',
  wornCount: worn,
  isFavorite: fav,
  isStarterWardrobe: false,
  addedVia: 'manual',
  primaryImageUrl: 'https://example.com/$id.jpg',
  createdAt: DateTime.utc(2026, 11, 1),
  updatedAt: DateTime.utc(2026, 11, 1),
);

String _keptJson(List<WardrobeItem> items, {int? total}) => jsonEncode({
  'items': [for (final i in items) i.toJson()],
  'total': total ?? items.length,
});

/// Serves [items] for every list call, held until [gate] completes if set.
class _Service extends WardrobeService {
  _Service(this.items) : super(Dio());

  List<WardrobeItem> items;
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<WardrobeListResult> getItems({
    String? category,
    bool? isFavorite,
    bool? isStarter,
    int limit = 50,
    int offset = 0,
  }) async {
    calls++;
    await gate?.future;
    final page = isFavorite == true
        ? items.where((i) => i.isFavorite).toList()
        : items;
    return WardrobeListResult(
      items: page,
      total: page.length,
      limit: limit,
      offset: offset,
    );
  }

  @override
  Future<void> deleteItem(String itemId) async {}
}

WardrobeController _controller(_Service s) {
  final c = WardrobeController(s, keepOnPhone: true);
  addTearDown(c.dispose);
  return c;
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  test('an item survives the JSON round trip unchanged', () {
    final i = _item(
      'a',
      worn: 3,
      fav: true,
    ).copyWith(favoritedAt: DateTime.utc(2026, 11, 2));
    expect(
      jsonEncode(WardrobeItem.fromJson(i.toJson()).toJson()),
      jsonEncode(i.toJson()),
    );
  });

  test('first visit ever: loads with a spinner and keeps the grid', () async {
    SharedPreferences.setMockInitialValues({});
    final s = _Service([_item('a'), _item('b')])..gate = Completer<void>();
    final c = _controller(s);

    unawaited(c.open());
    await _settle();
    expect(c.state.loading, isTrue);
    expect(c.state.settled, isFalse);

    s.gate!.complete();
    await _settle();
    expect(c.state.items.map((i) => i.id), ['a', 'b']);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SessionStore.wardrobeCacheKey), isNotNull);
  });

  test(
    'later launches: kept grid at once; unchanged refresh → untouched',
    () async {
      final items = [_item('a'), _item('b')];
      SharedPreferences.setMockInitialValues({
        SessionStore.wardrobeCacheKey: _keptJson(items),
      });
      final s = _Service(items)..gate = Completer<void>();
      final c = _controller(s);
      var updates = 0;
      c.addListener((_) => updates++, fireImmediately: false);

      unawaited(c.open());
      await _settle();
      expect(c.state.loading, isFalse); // no spinner
      expect(c.state.settled, isTrue);
      expect(c.state.items.map((i) => i.id), ['a', 'b']);
      expect(s.calls, 1); // refreshing in the background
      final shown = c.state;
      final before = updates;

      s.gate!.complete();
      await _settle();
      expect(updates, before);
      expect(identical(c.state, shown), isTrue);
    },
  );

  test('later launches: a changed grid replaces the kept one', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.wardrobeCacheKey: _keptJson([_item('a'), _item('b')]),
    });
    for (final fresh in [
      [_item('a'), _item('b'), _item('c')], // added
      [_item('b')], // removed
      [_item('a', worn: 1), _item('b')], // worn
      [_item('a', fav: true), _item('b')], // hearted
    ]) {
      final c = _controller(_Service(fresh));
      await c.open();
      await _settle();
      expect(
        jsonEncode([for (final i in c.state.items) i.toJson()]),
        jsonEncode([for (final i in fresh) i.toJson()]),
      );
    }
  });

  test(
    'returning to the tab refreshes quietly; no change → no update',
    () async {
      SharedPreferences.setMockInitialValues({});
      final s = _Service([_item('a')]);
      final c = _controller(s);
      await c.open();
      var updates = 0;
      c.addListener((_) => updates++, fireImmediately: false);

      await c.open(); // second visit
      expect(s.calls, 2);
      expect(updates, 0);

      s.items = [_item('a'), _item('b')];
      await c.refreshQuietly();
      expect(updates, 1);
      expect(c.state.items.length, 2);
      expect(c.state.loading, isFalse); // never a spinner
    },
  );

  test('a delete during a background refresh is not undone by it', () async {
    SharedPreferences.setMockInitialValues({});
    final s = _Service([_item('a'), _item('b')]);
    final c = _controller(s);
    await c.open();

    s.gate = Completer<void>();
    final refresh = c.refreshQuietly(); // fetched before the delete…
    await c.deleteItem('a');
    s.gate!.complete();
    await refresh;
    expect(c.state.items.map((i) => i.id), ['b']); // …so it's dropped
  });

  test('signing out drops the kept grid', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.wardrobeCacheKey: _keptJson([_item('a')]),
    });
    await SessionStore.clear();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SessionStore.wardrobeCacheKey), isNull);
  });
}
