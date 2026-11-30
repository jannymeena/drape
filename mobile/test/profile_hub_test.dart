import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/profile/models/profile_hub.dart';
import 'package:mobile/modules/profile/profile_hub_service.dart';
import 'package:mobile/modules/profile/profile_labels.dart';
import 'package:mobile/modules/profile/screens/profile_hub_screen.dart';

Map<String, dynamic> _hubJson() => {
  'account': {
    'display_name': 'Kugan Ravi',
    'email': 'k@example.com',
    'auth_method': 'email',
    'avatar_url': null,
    'member_since': '2026-01-02T00:00:00Z',
  },
  'plan': {'is_pro': false, 'source': null, 'pro_until': null},
  'percent_complete': 62,
  'next_nudge': 'Add your sizes to improve fit suggestions',
  'measurements_added': 4,
  'style': {
    'shopping_style': 'womens',
    'age_range': '25-34',
    'style_goals': ['polished'],
    'personalize': true,
    'changed_at': {'body_shape': '2026-10-12T10:00:00Z'},
    'style_profile': {
      'body_shape': 'hourglass',
      'fit_tops': 'regular',
      'fit_bottoms': 'relaxed',
      'style_aesthetics': ['minimalist'],
      'skin_shade': 5,
      'undertone': 'warm',
      'color_palettes': ['earth_tones', 'jewel_tones'],
      'occupations': ['marketing'],
      'dress_code': 'business_casual',
      'accessories': 'minimal',
      'brand_tier': 'premium',
      'budget_band': '50_150',
      'three_month_feelings': ['confident_anywhere', 'found_my_look'],
      'sizes': {'tops': 'S', 'bottoms': '28'},
    },
  },
  'settings': {
    'theme': 'light',
    'unit_system': 'imperial',
    'currency': 'CAD',
    'language': 'en',
    'outfit_reminder_time': '07:30',
    'weather_alerts': true,
    'outfit_reminders': true,
    'shopping_suggestions': false,
  },
  'referral': {'activated': 3, 'in_cycle': 3, 'goal': 10},
};

void main() {
  group('ProfileLabels read answers back in Blueprint words', () {
    final p = ProfileHub.fromJson(_hubJson()).style;

    test('About You', () {
      expect(ProfileLabels.skin(p), 'Tone 5 · Warm');
      expect(ProfileLabels.sizes(p.sizes), 'Tops S · Bottoms 28');
      expect(ProfileLabels.age(p), '25–34');
      expect(ProfileLabels.measurements(4), '4 of 8 added');
    });

    test('Your Style', () {
      expect(ProfileLabels.colours(p), 'Earth tones, Jewel tones');
      expect(ProfileLabels.fit(p), 'Regular fit tops · Relaxed fit bottoms');
      expect(ProfileLabels.work(p), 'Marketing · Business Casual');
      expect(ProfileLabels.brandsAndBudget(p), r'Premium brands · $50 to $150');
      expect(ProfileLabels.goals(p), 'Confident wherever I go + 2');
    });

    test('unanswered reads Not set; last changed is dated', () {
      const empty = StyleProfile();
      expect(ProfileLabels.bodyShape(empty), 'Not set');
      expect(ProfileLabels.sizes(empty.sizes), 'Not set');
      expect(
        ProfileLabels.lastChanged(p.lastChanged(const ['body_shape'])),
        'Last changed Oct 12',
      );
      expect(ProfileLabels.initials('Kugan Ravi'), 'KR');
    });
  });

  testWidgets('the hub shows the profile and search filters its rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 5000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileHubProvider.overrideWith(
            (ref) async => ProfileHub.fromJson(_hubJson()),
          ),
          profileMeasurementsProvider.overrideWith((ref) async => null),
        ],
        child: const MaterialApp(home: ProfileHubScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kugan Ravi'), findsWidgets);
    expect(find.text('Style profile 62% complete'), findsOneWidget);
    expect(
      find.text('Add your sizes to improve fit suggestions'),
      findsOneWidget,
    );
    expect(find.text('3 of 10 friends activated'), findsOneWidget);
    expect(find.text('Tone 5 · Warm'), findsOneWidget);
    // Only what works: no placeholder or do-nothing rows.
    for (final gone in [
      'Wardrobe Wrapped',
      'Language',
      'Weather alerts',
      'Deal drops',
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(find.text('Outfit reminders'), findsOneWidget);

    await tester.tap(find.byTooltip('Search settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'currency');
    await tester.pumpAndSettle();
    expect(find.text('Currency'), findsOneWidget);
    expect(find.text('Body shape'), findsNothing);
    expect(find.text('Sign Out'), findsNothing);
  });
}
