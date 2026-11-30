import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/profile/models/profile_hub.dart';
import 'package:mobile/modules/profile/profile_hub_service.dart';
import 'package:mobile/modules/stylist/chat_controller.dart';
import 'package:mobile/modules/stylist/models/stylist.dart';
import 'package:mobile/modules/stylist/screens/stylist_screen.dart';
import 'package:mobile/modules/stylist/stylist_service.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_mutations.dart';
import 'package:mobile/modules/wardrobe/wardrobe_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _usage(int used, int limit) => {
  'used': used,
  'limit': limit,
  'remaining': limit - used,
  'percentage': used / limit * 100,
};

class _Service extends StylistService {
  _Service(this.complete) : super(Dio());
  final bool complete;

  @override
  Future<StylistHome> home() async => StylistHome.fromJson({
    'first_name': 'Dev',
    'wardrobe_count': 0,
    'has_measurements': complete,
    'palette': null,
    'prompts': const [],
    'tip': {'title': 'Tip', 'body': 'Body.'},
    'chats': _usage(2, 25),
    'buy_checks': _usage(0, 5),
    'is_pro': false,
  });
}

ProfileHub _hub(int added) => ProfileHub.fromJson({
  'account': {
    'display_name': 'Dev User',
    'email': 'dev@example.com',
    'auth_method': 'email',
    'avatar_url': null,
    'member_since': '2026-01-02T00:00:00Z',
  },
  'plan': {'is_pro': false, 'source': null, 'pro_until': null},
  'percent_complete': 10,
  'next_nudge': null,
  'measurements_added': added,
  'style': {
    'shopping_style': 'womens',
    'age_range': null,
    'style_goals': const [],
    'personalize': true,
    'changed_at': const {},
    'style_profile': const {},
  },
  'settings': {
    'theme': 'light',
    'unit_system': 'metric',
    'currency': 'CAD',
    'language': 'en',
    'outfit_reminder_time': '07:30',
    'weather_alerts': true,
    'outfit_reminders': true,
    'shopping_suggestions': false,
  },
  'referral': {'activated': 0, 'in_cycle': 0, 'goal': 10},
});

Future<void> _pump(
  WidgetTester tester, {
  required bool complete,
  required int added,
}) async {
  tester.view.physicalSize = const Size(1200, 5000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        stylistServiceProvider.overrideWithValue(_Service(complete)),
        chatLocationProvider.overrideWithValue(() async => null),
        profileHubProvider.overrideWith((ref) async => _hub(added)),
        wardrobeCapacityProvider.overrideWith(
          (ref) async =>
              const WardrobeCapacity(used: 0, isPro: false, visibleTotal: 0),
        ),
      ],
      child: const MaterialApp(home: StylistScreen()),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('none saved: "Add measurements"', (tester) async {
    await _pump(tester, complete: false, added: 0);
    expect(find.text('Add measurements'), findsOneWidget);
  });

  testWidgets('some saved: how far along, like Profile', (tester) async {
    await _pump(tester, complete: false, added: 4);
    expect(find.text('4 of 8 measurements'), findsOneWidget);
    expect(find.text('Add measurements'), findsNothing);
  });

  testWidgets('complete: "Your measurements"', (tester) async {
    await _pump(tester, complete: true, added: 7);
    expect(find.text('Your measurements'), findsOneWidget);
    expect(find.textContaining('of 8 measurements'), findsNothing);
  });
}
