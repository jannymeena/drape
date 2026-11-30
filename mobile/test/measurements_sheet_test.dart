import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/auth/models/current_user.dart';
import 'package:mobile/modules/onboarding/models/measurements_draft.dart';
import 'package:mobile/modules/profile/models/profile_hub.dart';
import 'package:mobile/modules/profile/profile_hub_service.dart';
import 'package:mobile/modules/profile/profile_service.dart';
import 'package:mobile/modules/profile/widgets/measurements_sheet.dart';
import 'package:mobile/shared/providers/network_provider.dart';
import 'package:mobile/shared/widgets/app_switch.dart';

/// Records every request; answers 200 with an empty body.
class _Server implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ProfileHub _hub({bool fit = false}) => ProfileHub.fromJson({
  'account': {
    'display_name': 'Dev User',
    'email': 'dev@example.com',
    'auth_method': 'email',
    'avatar_url': null,
    'member_since': '2026-01-02T00:00:00Z',
  },
  'plan': {'is_pro': false, 'source': null, 'pro_until': null},
  'percent_complete': 10,
  'measurements_added': 4,
  'measurements_complete': false,
  'use_measurements_for_fit': fit,
  'style': {
    'shopping_style': 'womens',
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

Future<_Server> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 4000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final server = _Server();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(Dio()..httpClientAdapter = server),
        profileHubProvider.overrideWith((ref) async => _hub()),
        profileMeasurementsProvider.overrideWith(
          (ref) async => const MeasurementsDraft(),
        ),
        currentUserProvider.overrideWith(
          (ref) async => CurrentUser(
            id: 'u1',
            email: 'dev@example.com',
            displayName: 'Dev User',
            role: 'customer',
            createdAt: DateTime(2026),
          ),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMeasurementsSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return server;
}

void main() {
  testWidgets('required: height, shoulders, chest, waist, hips', (
    tester,
  ) async {
    await _open(tester);

    double top(String t) => tester.getTopLeft(find.text(t)).dy;
    final optional = top('OPTIONAL');
    for (final f in ['Height', 'Shoulders', 'Chest', 'Waist', 'Hips']) {
      expect(top(f), lessThan(optional), reason: '$f is required');
    }
    for (final f in ['Weight', 'Inseam', 'Thigh']) {
      expect(top(f), greaterThan(optional), reason: '$f is optional');
    }
  });

  testWidgets('"Use my measurements for fit": off by default, saved on tap', (
    tester,
  ) async {
    final server = await _open(tester);

    expect(find.text('Use my measurements for fit'), findsOneWidget);
    final sw = find.byType(AppSwitch);
    expect(tester.widget<AppSwitch>(sw).value, isFalse);

    await tester.ensureVisible(sw);
    await tester.tap(sw);
    await tester.pumpAndSettle();

    expect(tester.widget<AppSwitch>(sw).value, isTrue);
    final patch = server.requests.singleWhere((r) => r.method == 'PATCH');
    expect(patch.path, '/users/u1');
    expect(patch.data, {'use_measurements_for_fit': true});
  });
}
