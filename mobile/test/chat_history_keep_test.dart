import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/stylist/models/stylist.dart';
import 'package:mobile/modules/stylist/stylist_service.dart';
import 'package:mobile/shared/models/api_error.dart';
import 'package:mobile/shared/services/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _history(List<String> titles) => jsonEncode({
  'conversations': [
    for (final (i, t) in titles.indexed)
      {
        'id': 'c$i',
        'title': t,
        'messages': const [],
        'updated_at': '2026-11-30T14:00:00Z',
      },
  ],
});

/// Serves [raw] for the history, held until [gate] completes if set.
class _Service extends StylistService {
  _Service() : super(Dio());

  String raw = _history(['Dinner on Friday']);
  Completer<void>? gate;
  ApiException? fail;
  int calls = 0;

  @override
  Future<String> historyRaw() async {
    calls++;
    await gate?.future;
    if (fail != null) throw fail!;
    return raw;
  }
}

ProviderContainer _container(_Service s) {
  final c = ProviderContainer(
    overrides: [stylistServiceProvider.overrideWithValue(s)],
  );
  addTearDown(c.dispose);
  return c;
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

List<String> _titles(AsyncValue<List<ChatConversation>> v) => [
  for (final c in v.value ?? const <ChatConversation>[]) c.title,
];

void main() {
  test('first visit ever: loading, then the fetched history', () async {
    SharedPreferences.setMockInitialValues({});
    final s = _Service()..gate = Completer<void>();
    final c = _container(s);
    c.listen(chatHistoryProvider, (_, _) {});

    await _settle();
    expect(c.read(chatHistoryProvider).isLoading, isTrue);
    s.gate!.complete();
    await _settle();
    expect(_titles(c.read(chatHistoryProvider)), ['Dinner on Friday']);
  });

  test(
    'later visits: the kept history at once; unchanged → no update',
    () async {
      SharedPreferences.setMockInitialValues({
        SessionStore.chatHistoryCacheKey: _history(['Dinner on Friday']),
      });
      final s = _Service()..gate = Completer<void>();
      final c = _container(s);
      var values = 0;
      c.listen<AsyncValue<List<ChatConversation>>>(chatHistoryProvider, (_, n) {
        if (n.hasValue) values++;
      });

      await _settle();
      expect(values, 1); // shown before the server answers — no spinner
      expect(_titles(c.read(chatHistoryProvider)), ['Dinner on Friday']);

      s.gate!.complete();
      await _settle();
      expect(values, 1);
    },
  );

  test('a new chat on the server replaces the kept history', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.chatHistoryCacheKey: _history(['Dinner on Friday']),
    });
    final s = _Service()..raw = _history(['Rainy day', 'Dinner on Friday']);
    final c = _container(s);
    c.listen(chatHistoryProvider, (_, _) {});
    await _settle();
    expect(_titles(c.read(chatHistoryProvider)), [
      'Rainy day',
      'Dinner on Friday',
    ]);
  });

  test('offline with a kept history: it stays up, no error', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.chatHistoryCacheKey: _history(['Dinner on Friday']),
    });
    final s = _Service()
      ..fail = const ApiException(code: 'network', message: 'offline');
    final c = _container(s);
    c.listen(chatHistoryProvider, (_, _) {});
    await _settle();
    expect(c.read(chatHistoryProvider).hasError, isFalse);
    expect(_titles(c.read(chatHistoryProvider)), ['Dinner on Friday']);
  });

  test('unreadable kept copy and offline: the error shows', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.chatHistoryCacheKey: '{"old": true}',
    });
    final s = _Service()
      ..fail = const ApiException(code: 'network', message: 'offline');
    final c = _container(s);
    c.listen(chatHistoryProvider, (_, _) {});
    await _settle();
    expect(c.read(chatHistoryProvider).hasError, isTrue);
  });

  test('signing out drops the kept history', () async {
    SharedPreferences.setMockInitialValues({
      SessionStore.chatHistoryCacheKey: _history(['Dinner on Friday']),
    });
    await SessionStore.clear();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SessionStore.chatHistoryCacheKey), isNull);
  });
}
