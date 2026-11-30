import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/notifications/models/app_notification.dart';
import 'package:mobile/modules/notifications/notifications_controller.dart';
import 'package:mobile/modules/notifications/screens/notifications_screen.dart';
import 'package:mobile/modules/today/day_plans_service.dart';

import 'support/fake_day_plans_service.dart';

/// The backend's shape (`GET /notifications` items).
Map<String, dynamic> _wire(
  String id,
  String kind,
  String title,
  DateTime at, {
  bool read = false,
  Map<String, dynamic>? data,
}) => {
  'id': id,
  'kind': kind,
  'title': title,
  'body': 'Body of $title.',
  'data': data,
  'created_at': at.toUtc().toIso8601String(),
  'read': read,
};

List<AppNotification> _feed() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return [
    for (final j in [
      _wire(
        'r',
        'referral',
        'Maya T. joined with your link',
        now.subtract(const Duration(minutes: 5)),
        data: {'progress': 6, 'goal': 10, 'route': 'invite'},
      ),
      _wire(
        's',
        'streak',
        '7-day streak!',
        today.isBefore(now.subtract(const Duration(minutes: 10)))
            ? now.subtract(const Duration(minutes: 10))
            : today,
        data: {'days': 7},
      ),
      _wire(
        'l',
        'limit_reached',
        "You've hit this week's free limit",
        today.subtract(const Duration(days: 2)),
        read: true,
      ),
      // A kind this build doesn't know is skipped, not shown blank.
      _wire('x', 'wardrobe_wrapped', 'From the future', now),
    ])
      ?AppNotification.fromJson(j),
  ];
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  List<AppNotification>? feed,
}) async {
  tester.view.physicalSize = const Size(390, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final container = ProviderContainer(
    overrides: [
      dayPlansServiceProvider.overrideWithValue(FakeDayPlansService()),
      notificationsProvider.overrideWith(
        (ref) => NotificationsController.seeded(feed ?? _feed()),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: NotificationsScreen()),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  testWidgets('groups the server feed and counts unread', (tester) async {
    final container = await _pump(tester);

    expect(find.text('Notifications'), findsOneWidget);
    // The shared pushed-screen app bar: bold, left-aligned title.
    final title = tester.widget<Text>(find.text('Notifications')).style!;
    expect(title.fontWeight, FontWeight.w700);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('EARLIER THIS WEEK'), findsOneWidget);
    expect(find.text('Maya T. joined with your link'), findsOneWidget);
    expect(find.text('6 / 10 friends'), findsOneWidget);
    expect(find.text('7-day streak!'), findsOneWidget);
    expect(find.text("You've hit this week's free limit"), findsOneWidget);
    expect(find.text('From the future'), findsNothing);
    for (final a in ['Invite more', 'Share', 'See Pro']) {
      expect(find.text(a), findsOneWidget, reason: a);
    }
    // No mock-only samples.
    expect(find.text('Rain from 5 pm'), findsNothing);
    expect(container.read(unreadNotificationsProvider), 2);

    // Newest first.
    final maya = tester
        .getTopLeft(find.text('Maya T. joined with your link'))
        .dy;
    final streak = tester.getTopLeft(find.text('7-day streak!')).dy;
    expect(maya, lessThan(streak));
  });

  testWidgets('Mark all read clears the count and the button', (tester) async {
    final container = await _pump(tester);

    await tester.tap(find.text('Mark all read'));
    await tester.pump();

    expect(find.text('Mark all read'), findsNothing);
    expect(container.read(unreadNotificationsProvider), 0);
  });

  testWidgets('See Pro opens the upgrade sheet', (tester) async {
    final container = await _pump(tester);
    // Room for the Pro sheet's plan row in the test font.
    tester.view.physicalSize = const Size(900, 2400);
    await tester.pump();

    await tester.tap(find.text('See Pro'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    // It was already read: the count is unchanged.
    expect(container.read(unreadNotificationsProvider), 2);
  });

  testWidgets('empty feed shows the caught-up state', (tester) async {
    await _pump(tester, feed: const []);

    expect(find.text("You're all caught up"), findsOneWidget);
    expect(find.text('TODAY'), findsNothing);
  });

  testWidgets('before the first answer: a spinner, not "all caught up"', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationsProvider.overrideWith(
            (ref) => NotificationsController(null, load: false),
          ),
        ],
        child: const MaterialApp(home: NotificationsScreen()),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text("You're all caught up"), findsNothing);
  });
}
