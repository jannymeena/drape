import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/shop/models/browse.dart';
import 'package:mobile/modules/shop/widgets/shop_filters_sheet.dart';
import 'package:mobile/shared/providers/network_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every request fails: the sheet's live count just stays blank.
class _Offline implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw DioException(requestOptions: options);

  @override
  void close({bool force = false}) {}
}

Future<void> _open(
  WidgetTester tester, {
  required bool saleAvailable,
  ShopFilters current = const ShopFilters(),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(900, 4000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(Dio()..httpClientAdapter = _Offline()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showShopFiltersSheet(
                context,
                current: current,
                colourFacets: const [],
                mySizes: const {},
                saleAvailable: saleAvailable,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('"On sale only" shows when something is on sale', (tester) async {
    await _open(tester, saleAvailable: true);
    expect(find.text('On sale only'), findsOneWidget);
  });

  testWidgets('…and is hidden when nothing is', (tester) async {
    await _open(tester, saleAvailable: false);
    expect(find.text('On sale only'), findsNothing);
  });

  testWidgets('…unless it is already on, so it can be turned off', (
    tester,
  ) async {
    await _open(
      tester,
      saleAvailable: false,
      current: const ShopFilters(onSale: true),
    );
    expect(find.text('On sale only'), findsOneWidget);
  });
}
