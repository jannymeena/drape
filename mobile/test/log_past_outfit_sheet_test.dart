import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/my_outfits/widgets/log_past_outfit_sheet.dart';
import 'package:mobile/modules/today/today_service.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_item.dart';
import 'package:mobile/modules/wardrobe/wardrobe_service.dart';

class _Today extends TodayService {
  _Today() : super(Dio());
  final logged = <(DateTime, List<String>)>[];

  @override
  Future<void> logPastOutfit(DateTime day, List<String> itemIds) async {
    logged.add((day, itemIds));
  }
}

class _Wardrobe extends WardrobeService {
  _Wardrobe() : super(Dio());

  @override
  Future<WardrobeListResult> getItems({
    String? category,
    bool? isFavorite,
    bool? isStarter,
    int limit = 50,
    int offset = 0,
  }) async {
    WardrobeItem w(String id, String name, String category) =>
        WardrobeItem.fromJson({
          'id': id,
          'name': name,
          'category': category,
          'created_at': '2026-11-01T00:00:00Z',
          'updated_at': '2026-11-01T00:00:00Z',
        });
    return WardrobeListResult(
      items: [
        w('tee', 'White Tee', 'tops'),
        w('shirt', 'Oxford Shirt', 'tops'),
        w('jeans', 'Dark Jeans', 'bottoms'),
      ],
      total: 3,
      limit: limit,
      offset: offset,
    );
  }
}

void main() {
  testWidgets('pick pieces (one per slot) and save them for that day', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final today = _Today();
    bool? result;
    final day = DateTime(2026, 11, 27);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          todayServiceProvider.overrideWithValue(today),
          wardrobeServiceProvider.overrideWithValue(_Wardrobe()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await LogPastOutfitSheet.show(context, day),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('What did you wear?'), findsOneWidget);
    expect(find.text('Friday, Nov 27 · one piece per slot'), findsOneWidget);
    expect(find.text('Pick at least 2 pieces'), findsOneWidget);

    await tester.tap(find.text('White Tee'));
    await tester.tap(find.text('Oxford Shirt')); // replaces the tee
    await tester.pump();
    expect(find.text('Pick at least 2 pieces'), findsOneWidget);
    await tester.tap(find.text('Dark Jeans'));
    await tester.pump();
    await tester.tap(find.text('Save 2 pieces'));
    await tester.pumpAndSettle();

    expect(today.logged, hasLength(1));
    expect(today.logged.single.$1, day);
    expect(today.logged.single.$2, ['shirt', 'jeans']);
    expect(result, isTrue);
    expect(find.text('What did you wear?'), findsNothing);
  });
}
