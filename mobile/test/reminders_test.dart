import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/notifications/models/app_notification.dart';
import 'package:mobile/modules/notifications/reminders.dart';

List<PlannedReminder> _plan({
  required DateTime now,
  bool enabled = true,
  String morning = '07:30',
  Set<DateTime> planned = const {},
  StreakContext streak = const StreakContext(),
}) => planReminders(
  now: now,
  enabled: enabled,
  morningTime: morning,
  plannedDays: planned,
  streak: streak,
);

void main() {
  // Monday 30 Nov 2026, mid-afternoon.
  final now = DateTime(2026, 11, 30, 15, 0);

  test('off: nothing is scheduled (and pending ones get cleared)', () {
    expect(_plan(now: now, enabled: false), isEmpty);
  });

  test('outfit reminder: next occurrence of the user’s time, daily', () {
    final m = _plan(now: now).firstWhere((r) => r.id == morningReminderId);
    expect(m.at, DateTime(2026, 12, 1, 7, 30)); // today's 07:30 has passed
    expect(m.daily, isTrue);

    final early = _plan(now: DateTime(2026, 11, 30, 6, 0), morning: '08:15');
    expect(
      early.firstWhere((r) => r.id == morningReminderId).at,
      DateTime(2026, 11, 30, 8, 15),
    );
  });

  test('plan tomorrow: 8 pm on evenings whose next day has no plan', () {
    final planned = {DateTime(2026, 12, 1), DateTime(2026, 12, 3)};
    final evenings = _plan(
      now: now,
      planned: planned,
    ).where((r) => r.id >= planReminderBaseId).map((r) => r.at).toList();
    expect(evenings, [
      // Mon → Tue is planned: no reminder tonight.
      DateTime(2026, 12, 1, 20), // Tue → Wed open
      // Wed → Thu planned.
      DateTime(2026, 12, 3, 20), // Thu → Fri open
      DateTime(2026, 12, 4, 20), // Fri → Sat open
      DateTime(2026, 12, 5, 20), // Sat → Sun open (last day of the loaded week)
    ]);
    // Only one per evening, with distinct ids.
    final ids = _plan(now: now).map((r) => r.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  test('plan tomorrow: tonight’s is skipped once 8 pm has passed', () {
    final late = DateTime(2026, 11, 30, 21, 0);
    final first = _plan(
      now: late,
    ).where((r) => r.id >= planReminderBaseId).first;
    expect(first.at, DateTime(2026, 12, 1, 20));
  });

  test('streak: 7 pm tonight only for a live 2+ day streak not yet logged', () {
    PlannedReminder? streakOf(StreakContext s, {DateTime? at}) => _plan(
      now: at ?? now,
      streak: s,
    ).where((r) => r.id == streakReminderId).firstOrNull;

    final r = streakOf(const StreakContext(days: 5));
    expect(r?.at, DateTime(2026, 11, 30, 19));
    expect(r?.title, 'Keep your 5-day streak going 🔥');

    expect(streakOf(const StreakContext(days: 5, loggedToday: true)), isNull);
    expect(streakOf(const StreakContext(days: 1)), isNull);
    expect(streakOf(const StreakContext()), isNull);
    expect(
      streakOf(
        const StreakContext(days: 5),
        at: DateTime(2026, 11, 30, 19, 30),
      ),
      isNull,
    );
  });

  test('after midnight it is still the evening before (5 am app day)', () {
    // 1 am Tuesday is Monday's app day: its 8 pm is past, so the first
    // plan reminder is Tuesday evening (for Wednesday).
    final small = DateTime(2026, 12, 1, 1, 0);
    final first = _plan(
      now: small,
    ).where((r) => r.id >= planReminderBaseId).first;
    expect(first.at, DateTime(2026, 12, 1, 20));
  });
}
