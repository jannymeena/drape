import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers/network_provider.dart';
import '../../shared/providers/session_epoch.dart';
import 'models/app_notification.dart';

class NotificationsState {
  const NotificationsState({
    this.items = const [],
    this.loaded = false,
    this.streak = const StreakContext(),
  });

  /// Newest first.
  final List<AppNotification> items;

  /// The first fetch has answered (until then the screen shows a spinner,
  /// never a false "all caught up").
  final bool loaded;

  /// For the evening streak reminder the phone schedules itself.
  final StreakContext streak;

  int get unread => items.where((n) => n.unread).length;
}

/// The Notifications feed (`GET /notifications`). Loaded when the session
/// starts (the bell's dot on Today) and refreshed whenever the screen opens
/// or Today comes back; read marks are applied at once and sent in the
/// background. Failures keep what's showing.
class NotificationsController extends StateNotifier<NotificationsState> {
  NotificationsController(this._dio, {bool load = true})
    : super(const NotificationsState()) {
    if (load) unawaited(this.load());
  }

  /// A feed that's already known and never fetched (tests, previews).
  NotificationsController.seeded(
    List<AppNotification> items, {
    StreakContext streak = const StreakContext(),
  }) : _dio = null,
       super(NotificationsState(items: items, loaded: true, streak: streak));

  final Dio? _dio;

  Future<void> load() async {
    final dio = _dio;
    if (dio == null) return;
    try {
      final r = await dio.get<Map<String, dynamic>>('/notifications');
      if (!mounted) return;
      final j = r.data!;
      state = NotificationsState(
        loaded: true,
        items: [
          for (final e in (j['items'] as List? ?? const []))
            ?AppNotification.fromJson((e as Map).cast<String, dynamic>()),
        ],
        streak: StreakContext.fromJson(
          (j['reminders'] as Map?)?.cast<String, dynamic>(),
        ),
      );
    } on DioException {
      if (mounted && !state.loaded) {
        state = NotificationsState(items: state.items, loaded: true);
      }
    }
  }

  void markRead(String id) {
    if (!state.items.any((n) => n.id == id && n.unread)) return;
    _set([
      for (final n in state.items) n.id == id ? n.copyWith(unread: false) : n,
    ]);
    _send('/notifications/$id/read');
  }

  void markAllRead() {
    if (state.unread == 0) return;
    _set([for (final n in state.items) n.copyWith(unread: false)]);
    _send('/notifications/read-all');
  }

  void _set(List<AppNotification> items) => state = NotificationsState(
    items: items,
    loaded: state.loaded,
    streak: state.streak,
  );

  void _send(String path) {
    final dio = _dio;
    if (dio == null) return;
    // Best-effort: the next load shows the server's view either way.
    unawaited(dio.post<void>(path).then((_) {}, onError: (_) {}));
  }
}

final notificationsProvider =
    StateNotifierProvider<NotificationsController, NotificationsState>((ref) {
      ref.watch(sessionEpochProvider); // user-scoped
      return NotificationsController(ref.read(dioProvider));
    });

/// Unread count for the bell's dot on Today.
final unreadNotificationsProvider = Provider<int>(
  (ref) => ref.watch(notificationsProvider).unread,
);
