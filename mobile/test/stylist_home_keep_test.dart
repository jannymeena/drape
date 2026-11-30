import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/profile/models/profile_hub.dart';
import 'package:mobile/modules/profile/profile_hub_service.dart';
import 'package:mobile/modules/stylist/models/stylist.dart';
import 'package:mobile/modules/stylist/stylist_service.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_mutations.dart';
import 'package:mobile/modules/wardrobe/wardrobe_service.dart';
import 'package:mobile/shared/models/api_error.dart';
import 'package:mobile/shared/services/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _usage(int used, int limit) => {
  'used': used,
  'limit': limit,
  'remaining': limit - used,
  'percentage': used / limit * 100,
};

Map<String, dynamic> _home({
  int chatsUsed = 2,
  String tip = 'Roll, Don’t Fold',
}) => {
  'first_name': 'Dev',
  'wardrobe_count': 0,
  'has_measurements': false,
  'palette': null,
  'prompts': [
    {'kind': 'gaps', 'text': "What's missing from my wardrobe?"},
  ],
  'tip': {'title': tip, 'body': 'Body.'},
  'chats': _usage(chatsUsed, 25),
  'buy_checks': _usage(0, 5),
  'is_pro': false,
};

/// Serves [body] from `home()`, held until [gate] completes if set.
class _Service extends StylistService {
  _Service() : super(Dio());

  Map<String, dynamic> body = _home();
  Completer<void>? gate;
  ApiException? fail;
  int calls = 0;

  @override
  Future<StylistHome> home() async {
    calls++;
    await gate?.future;
    if (fail != null) throw fail!;
    return StylistHome.fromJson(body);
  }
}

ProviderContainer _container(_Service s) {
  final c = ProviderContainer(
    overrides: [
      stylistServiceProvider.overrideWithValue(s),
      // The measurements count it listens to: never loads here.
      profileHubProvider.overrideWith((_) => Completer<ProfileHub>().future),
      // The wardrobe-size listener: a fixed wardrobe, no network.
      wardrobeCapacityProvider.overrideWith(
        (_) async =>
            const WardrobeCapacity(used: 0, isPro: false, visibleTotal: 0),
      ),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  test('first visit ever: loading, then the fetched home', () async {
    SharedPreferences.setMockInitialValues({});
    final s = _Service()..gate = Completer<void>();
    final c = _container(s);
    c.listen(stylistHomeProvider, (_, _) {});

    await _settle();
    expect(c.read(stylistHomeProvider).isLoading, isTrue);
    s.gate!.complete();
    await _settle();
    expect(c.read(stylistHomeProvider).value!.chats.remaining, 23);
  });

  test('later visits: the kept home at once; unchanged → no update', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.stylistHomeCacheKey: jsonEncode(_home()),
    });
    final s = _Service()..gate = Completer<void>();
    final c = _container(s);
    final seen = <StylistHome>[];
    c.listen<AsyncValue<StylistHome>>(stylistHomeProvider, (_, next) {
      if (next.hasValue) seen.add(next.value!);
    });

    await _settle();
    expect(seen, hasLength(1)); // kept, before the server answers
    expect(s.calls, 1);

    s.gate!.complete(); // same home comes back
    await _settle();
    expect(seen, hasLength(1));
  });

  test('later visits: a changed home replaces the kept one', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.stylistHomeCacheKey: jsonEncode(_home()),
    });
    final s = _Service()..body = _home(chatsUsed: 3);
    final c = _container(s);
    c.listen(stylistHomeProvider, (_, _) {});
    await _settle();
    expect(c.read(stylistHomeProvider).value!.chats.remaining, 22);
  });

  test('a failed background fetch keeps the kept home on screen', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.stylistHomeCacheKey: jsonEncode(_home()),
    });
    final s = _Service()
      ..fail = const ApiException(code: 'network', message: 'offline');
    final c = _container(s);
    c.listen(stylistHomeProvider, (_, _) {});
    await _settle();
    final v = c.read(stylistHomeProvider);
    expect(v.hasError, isFalse);
    expect(v.value!.tip.title, 'Roll, Don’t Fold');
  });

  test('nothing kept and the fetch fails: the error shows', () async {
    SharedPreferences.setMockInitialValues({});
    final s = _Service()
      ..fail = const ApiException(code: 'network', message: 'offline');
    final c = _container(s);
    c.listen(stylistHomeProvider, (_, _) {});
    await _settle();
    expect(c.read(stylistHomeProvider).hasError, isTrue);
  });

  test('returning to the tab re-runs it quietly', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.stylistHomeCacheKey: jsonEncode(_home()),
    });
    final s = _Service();
    final c = _container(s);
    c.listen(stylistHomeProvider, (_, _) {});
    await _settle();

    s.body = _home(tip: 'New tip');
    c.invalidate(stylistHomeProvider);
    // Still showing the old home while refreshing — never the skeleton.
    expect(c.read(stylistHomeProvider).value, isNotNull);
    await _settle();
    expect(s.calls, 2);
    expect(c.read(stylistHomeProvider).value!.tip.title, 'New tip');
  });

  test('signing out drops the kept home', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.stylistHomeCacheKey: jsonEncode(_home()),
    });
    await SessionStore.clear();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SessionStore.stylistHomeCacheKey), isNull);
  });
}
