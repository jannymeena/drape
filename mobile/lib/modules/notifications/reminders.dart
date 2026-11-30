import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../profile/profile_hub_service.dart';
import '../today/day_plans_controller.dart';
import '../today/models/day_plan.dart';
import 'models/app_notification.dart';
import 'notifications_controller.dart';

/// Reminders the phone shows by itself (no server push): scheduled from
/// what the app knows each time it's used, and replaced on every change.
///
/// - **Outfit reminder** — daily at the user's time (Profile → Outfit
///   reminders, default 07:30); repeats even if the app isn't opened.
/// - **Keep your streak** — 19:00 today, when a streak of 2+ days is alive
///   and nothing is logged yet.
/// - **Plan tomorrow** — 20:00 on each of the next evenings whose next day
///   has no plan.
///
/// All of them follow "Enable Push Notifications" and "Outfit reminders".
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    this.daily = false,
  });

  final int id;

  /// Local wall-clock time of the (first) showing.
  final DateTime at;
  final String title;
  final String body;

  /// Repeats every day at [at]'s time.
  final bool daily;

  @override
  String toString() => 'PlannedReminder($id, $at, $title, daily: $daily)';
}

const morningReminderId = 1;
const streakReminderId = 2;
const planReminderBaseId = 10; // +0..+5, one per evening
const streakReminderHour = 19;
const planReminderHour = 20;

/// What to schedule now. [plannedDays] are the days (of the loaded
/// [nextSevenDays] window) that have a plan.
List<PlannedReminder> planReminders({
  required DateTime now,
  required bool enabled,
  required String morningTime,
  required Set<DateTime> plannedDays,
  required StreakContext streak,
}) {
  if (!enabled) return const [];
  final out = <PlannedReminder>[];

  // Outfit reminder: the next HH:MM, then daily.
  final parts = morningTime.split(':');
  final hour = int.tryParse(parts.first) ?? 7;
  final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 30 : 30;
  var morning = DateTime(now.year, now.month, now.day, hour, minute);
  if (!morning.isAfter(now)) {
    morning = DateTime(now.year, now.month, now.day + 1, hour, minute);
  }
  out.add(
    PlannedReminder(
      id: morningReminderId,
      at: morning,
      title: "Today's outfit is a tap away",
      body: 'Open Zoura for a look styled for today’s weather.',
      daily: true,
    ),
  );

  final today = appToday(now);

  // Keep the streak: tonight, if it's alive and today isn't logged.
  final streakAt = DateTime(
    today.year,
    today.month,
    today.day,
    streakReminderHour,
  );
  if (streak.days >= 2 && !streak.loggedToday && streakAt.isAfter(now)) {
    out.add(
      PlannedReminder(
        id: streakReminderId,
        at: streakAt,
        title: 'Keep your ${streak.days}-day streak going 🔥',
        body: 'Log what you wore today so it counts.',
      ),
    );
  }

  // Plan tomorrow: each evening whose next day (within the loaded week) is
  // still open.
  for (var i = 0; i < 6; i++) {
    final evening = DateTime(
      today.year,
      today.month,
      today.day + i,
      planReminderHour,
    );
    final tomorrow = DateTime(today.year, today.month, today.day + i + 1);
    if (!evening.isAfter(now) || plannedDays.contains(tomorrow)) continue;
    out.add(
      PlannedReminder(
        id: planReminderBaseId + i,
        at: evening,
        title: 'Plan tomorrow?',
        body: 'Tell Zoura what’s on and wake up to your outfit.',
      ),
    );
  }
  return out;
}

/// Where planned reminders go — the OS in the app, a recorder in tests.
abstract class ReminderSink {
  /// Asks to show notifications (once; the OS remembers the answer).
  Future<void> ensurePermission();

  /// Replaces every pending reminder with [reminders].
  Future<void> replaceAll(List<PlannedReminder> reminders);
}

/// `flutter_local_notifications` + the device's time zone. Best-effort: a
/// failure (no plugin in tests, permission denied) never reaches the UI.
class LocalReminderSink implements ReminderSink {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool>? _ready;
  bool _asked = false;

  Future<bool> _init() => _ready ??= () async {
    try {
      tz_data.initializeTimeZones();
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            // Asked for in ensurePermission, after onboarding.
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('reminders: init failed ($e)');
      return false;
    }
  }();

  @override
  Future<void> ensurePermission() async {
    if (_asked || !await _init()) return;
    _asked = true;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (e) {
      if (kDebugMode) debugPrint('reminders: permission failed ($e)');
    }
  }

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription: 'Outfit, streak and plan-tomorrow reminders',
    ),
    iOS: DarwinNotificationDetails(),
  );

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async {
    if (!await _init()) return;
    try {
      // Pending only: a reminder already showing stays in the tray.
      await _plugin.cancelAllPendingNotifications();
      for (final r in reminders) {
        await _plugin.zonedSchedule(
          id: r.id,
          scheduledDate: tz.TZDateTime.from(r.at, tz.local),
          notificationDetails: _details,
          // Inexact: no "alarms & reminders" permission; a few minutes'
          // drift is fine for a nudge.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: r.title,
          body: r.body,
          matchDateTimeComponents: r.daily ? DateTimeComponents.time : null,
        );
      }
      if (kDebugMode) debugPrint('reminders: scheduled $reminders');
    } catch (e) {
      if (kDebugMode) debugPrint('reminders: scheduling failed ($e)');
    }
  }
}

final reminderSinkProvider = Provider<ReminderSink>(
  (ref) => LocalReminderSink(),
);

/// Keeps the scheduled reminders in step with the settings, the week's
/// plans and the streak. Kept alive by the tab shell; [requestPermission]
/// is called from Today after onboarding.
class ReminderSync {
  ReminderSync(this._ref) {
    void changed(Object? _, Object? _) => _schedule();
    _ref.listen(profileHubProvider, changed);
    _ref.listen(dayPlansProvider, changed);
    _ref.listen(notificationsProvider.select((s) => s.streak), changed);
    _schedule();
  }

  final Ref _ref;
  bool _queued = false;
  bool _disposed = false;
  bool _permissionWanted = false;

  /// Today (post-onboarding) is where the OS prompt may appear; it's shown
  /// once the settings say reminders are on.
  void requestPermission() {
    _permissionWanted = true;
    _schedule();
  }

  /// Several sources often change together (session start): sync once,
  /// after the current batch of changes.
  void _schedule() {
    if (_queued) return;
    _queued = true;
    scheduleMicrotask(() {
      _queued = false;
      if (!_disposed) unawaited(sync());
    });
  }

  /// Re-plans and replaces the pending reminders now. Waits for the
  /// settings: until they've loaded nothing is changed.
  Future<void> sync() async {
    final settings = _ref.read(profileHubProvider).valueOrNull?.settings;
    if (settings == null) return;
    final enabled = settings.pushEnabled && settings.outfitReminders;
    final sink = _ref.read(reminderSinkProvider);
    if (enabled && _permissionWanted) await sink.ensurePermission();
    final reminders = planReminders(
      now: DateTime.now(),
      enabled: enabled,
      morningTime: settings.outfitReminderTime,
      plannedDays: _ref.read(dayPlansProvider).keys.map(dayOnly).toSet(),
      streak: _ref.read(notificationsProvider).streak,
    );
    await sink.replaceAll(reminders);
  }

  void dispose() => _disposed = true;
}

final reminderSyncProvider = Provider<ReminderSync>((ref) {
  final sync = ReminderSync(ref);
  ref.onDispose(sync.dispose);
  return sync;
});
