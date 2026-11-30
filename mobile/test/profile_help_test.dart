import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/profile/models/app_settings.dart';
import 'package:mobile/modules/profile/profile_hub_service.dart';
import 'package:mobile/modules/profile/screens/faqs_screen.dart';
import 'package:mobile/modules/profile/screens/notifications_preferences_screen.dart';
import 'package:mobile/modules/profile/screens/report_bug_screen.dart';
import 'package:mobile/modules/profile/settings_service.dart';

AppSettings _settings() => AppSettings.fromJson({
  'push_enabled': true,
  'outfit_reminders': true,
  'outfit_reminder_time': '07:30',
});

/// Records settings saves without the network.
class _Settings extends SettingsService {
  _Settings() : super(Dio());
  final saved = <Map<String, dynamic>>[];

  @override
  Future<AppSettings> getSettings() async => _settings();

  @override
  Future<AppSettings> updateSettings(Map<String, dynamic> changes) async {
    saved.add(changes);
    return _settings();
  }
}

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  _Settings? settings,
}) async {
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsServiceProvider.overrideWithValue(settings ?? _Settings()),
        profileHubProvider.overrideWith((ref) async => throw 'offline'),
      ],
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('notification settings: only what works, the real time', (
    tester,
  ) async {
    final settings = _Settings();
    await _pump(
      tester,
      const NotificationsPreferencesScreen(),
      settings: settings,
    );

    expect(find.text('Enable Push Notifications'), findsOneWidget);
    expect(find.text('Outfit Reminders'), findsOneWidget);
    expect(find.text('7:30 AM'), findsOneWidget);
    for (final gone in [
      'Daily Outfit Suggestions',
      'Shopping Suggestions',
      'Wardrobe Insights',
      'Enable Quiet Hours',
      'Weekly Summary',
      'DAILY',
      '[CHANGE TIME]',
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(find.textContaining('Toronto'), findsNothing);

    // CHANGE opens the time picker; a new time is saved.
    await tester.tap(find.text('CHANGE'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(settings.saved.single, {'outfit_reminder_time': '07:30'});
  });

  testWidgets('FAQs: search narrows to matching answers', (tester) async {
    await _pump(tester, const FaqsScreen());
    expect(find.text('Buy or Skip and Shopping'), findsOneWidget);

    // Matching groups open with their answers; the rest drop out.
    await tester.enterText(find.byType(TextField), 'cancel');
    await tester.pumpAndSettle();
    expect(find.text('How do I change or cancel my plan?'), findsOneWidget);
    expect(find.text('Buy or Skip and Shopping'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No answers for “zzz”.'), findsOneWidget);
  });

  testWidgets('FAQs: a topic shows just that topic, opened', (tester) async {
    await _pump(tester, const FaqsScreen(topic: 'technical', query: 'login'));
    expect(find.text('I can\'t sign in (login issues)'), findsOneWidget);
    expect(find.text('What is Buy or Skip?'), findsNothing);
    expect(find.textContaining('Forgot password'), findsOneWidget);
  });

  testWidgets('FAQ answers match the app', (tester) async {
    final text = [
      for (final (_, _, g) in faqTopics)
        for (final i in g.items) '${i.question} ${i.answer}',
    ].join(' ');
    expect(text, isNot(contains('Arm Length')));
    expect(text, isNot(contains('barcode')));
    expect(text, isNot(contains('calendar')));
    expect(text, contains('height, shoulders, chest, waist and hips'));
  });

  testWidgets('report a bug has no fake screenshot section', (tester) async {
    await _pump(tester, const ReportBugScreen());
    expect(find.text('SCREENSHOTS (OPTIONAL)'), findsNothing);
  });
}
