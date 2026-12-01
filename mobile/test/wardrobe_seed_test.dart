import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:mobile/modules/onboarding/screens/wardrobe_setup_screen.dart';
import 'package:mobile/modules/onboarding/wardrobe_seed/seed_add_item_screen.dart';
import 'package:mobile/modules/onboarding/wardrobe_seed/seed_batch_screen.dart';
import 'package:mobile/modules/onboarding/wardrobe_seed/seed_flow.dart';
import 'package:mobile/modules/onboarding/wardrobe_seed/seed_progress.dart';
import 'package:mobile/modules/wardrobe/image_pick.dart';
import 'package:mobile/modules/wardrobe/models/scan_detection.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_item.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_mutations.dart';
import 'package:mobile/modules/wardrobe/wardrobe_service.dart';

WardrobeItem _item(
  String id,
  String category, {
  String name = 'Item',
  String? color,
  String? subcategory,
}) => WardrobeItem.fromJson({
  'id': id,
  'name': name,
  'category': category,
  'color_name': ?color,
  'subcategory': ?subcategory,
  'created_at': '2026-11-24T00:00:00Z',
  'updated_at': '2026-11-24T00:00:00Z',
});

List<WardrobeItem> _mix(Map<String, int> counts) => [
  for (final e in counts.entries)
    for (var i = 0; i < e.value; i++) _item('${e.key}-$i', e.key),
];

/// Real items + scan answers; records creates.
class _FakeWardrobe extends WardrobeService {
  _FakeWardrobe({this.items = const [], this.detection}) : super(Dio());

  List<WardrobeItem> items;
  final ScanDetection? detection;
  final created = <WardrobeItemInput>[];
  int scans = 0;

  @override
  Future<WardrobeListResult> getItems({
    String? category,
    bool? isFavorite,
    bool? isStarter,
    int limit = 50,
    int offset = 0,
  }) async => WardrobeListResult(
    items: items,
    total: items.length,
    limit: limit,
    offset: offset,
  );

  @override
  Future<ScanItemResult> scanItem(PickedImage image) async {
    scans++;
    return ScanItemResult(detection: detection!, suggestManualEntry: false);
  }

  @override
  Future<WardrobeItem> createItem(WardrobeItemInput input) async {
    created.add(input);
    final item = _item(
      'new-${created.length}',
      input.category!,
      name: input.name!,
      color: input.colorName,
      subcategory: input.subcategory,
    );
    items = [...items, item];
    return item;
  }

  @override
  Future<WardrobeItem> addImages(
    String itemId,
    List<PickedImage> images,
  ) async => items.firstWhere((i) => i.id == itemId);
}

Future<void> _pump(
  WidgetTester tester,
  WardrobeService service,
  Widget screen,
) async {
  tester.view.physicalSize = const Size(390 * 3, 900 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/screen',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('home')),
        routes: [GoRoute(path: 'screen', builder: (_, _) => screen)],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        wardrobeServiceProvider.overrideWithValue(service),
        // Picked files are prepared off the fake clock in the app (an
        // isolate); here every file "prepares" to the same tiny JPEG.
        seedPhotoPrepProvider.overrideWithValue((_) async => _photo()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

PickedImage _photo() => PickedImage(
  bytes: Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 8))),
  filename: 'shirt.jpg',
  mimeType: 'image/jpeg',
);

/// Whether the hub's "Continue" button can be pressed.
bool _continueEnabled(WidgetTester tester) => tester
    .widget<FilledButton>(
      find.ancestor(
        of: find.text('Continue'),
        matching: find.byType(FilledButton),
      ),
    )
    .enabled;

void main() {
  group('SeedProgress', () {
    test('an empty wardrobe starts the seed', () {
      final p = SeedProgress.of(const []);
      expect(p.total, 0);
      expect(p.remaining, 14);
      expect(p.headline, 'Start your curated wardrobe');
    });

    test('the minimum: 2 tops + 2 bottoms, or 2 dresses for womenswear', () {
      const separates = SeedProgress({'tops': 2, 'bottoms': 1}, dresses: true);
      expect(separates.minimumMet, isFalse);
      expect(separates.toMinimum, 1);
      const met = SeedProgress({'tops': 2, 'bottoms': 2});
      expect(met.minimumMet, isTrue);
      expect(
        const SeedProgress({'dresses': 2}, dresses: true).minimumMet,
        isTrue,
      );
      expect(const SeedProgress({'dresses': 2}).minimumMet, isFalse);
      expect(const SeedProgress({}, dresses: true).toMinimum, 2);
      expect(const SeedProgress({}).toMinimum, 4);
      // A row is green from its minimum; a 0-minimum row from its first piece.
      final shoes = seedTargets.firstWhere((t) => t.category == 'shoes');
      expect(const SeedProgress({}).rowMet(shoes), isFalse);
      expect(const SeedProgress({'shoes': 1}).rowMet(shoes), isTrue);
    });

    test('asks for the category furthest from its target (the mock: 9/14)', () {
      final p = SeedProgress.of(
        _mix({
          'tops': 3,
          'bottoms': 3,
          'shoes': 2,
          'outerwear': 1,
        }).map((i) => i.category),
      );
      expect(p.total, 9);
      expect(p.headline, 'Almost there. Add 2 more tops.');
    });

    test('each row counts up to its suggestion; bonus pieces don\'t', () {
      final p = SeedProgress.of(
        _mix({
          'tops': 5,
          'bottoms': 4,
          'shoes': 3,
          'outerwear': 2,
        }).map((i) => i.category),
      );
      expect(p.complete, isTrue);
      expect(p.headline, 'Your wardrobe seed is ready.');

      final bonus = SeedProgress.of(
        _mix({
          'tops': 9,
          'bottoms': 4,
          'shoes': 3,
          'outerwear': 1,
          'bags': 2,
        }).map((i) => i.category),
      );
      expect(bonus.toward, 13); // extra tops and the bags don't count
      expect(bonus.complete, isFalse);
      final short = SeedProgress.of(
        _mix({
          'tops': 5,
          'bottoms': 4,
          'shoes': 3,
          'outerwear': 1,
        }).map((i) => i.category),
      );
      expect(short.headline, 'Almost there. Add 1 more layer.');
    });
  });

  test('duplicates need a garment type, and ignore case', () {
    expect(seedDuplicateKey(category: 'tops', color: 'white'), isNull);
    expect(
      seedDuplicateKey(
        category: 'tops',
        color: 'White',
        subcategory: 'Oxford shirt',
      ),
      seedDuplicateKey(
        category: 'tops',
        color: 'white',
        subcategory: 'oxford shirt',
      ),
    );
  });

  test('the verify swatches lead with the detected colour, without repeats', () {
    final swatches = seedVerifySwatches('Camel');
    expect(swatches, hasLength(6));
    expect(swatches.first.name, 'camel');
    expect(swatches.map((s) => s.name).toSet(), hasLength(6));
    // An unfamiliar colour still gets a (labelled) swatch, but no made-up hex.
    expect(seedVerifySwatches('teal').first.label, 'Teal');
    expect(seedKnownHex('teal'), isNull);
    expect(seedKnownHex('navy'), '#22324E');
  });

  testWidgets(
    'the hub offers Continue from the minimum, the starter until the goal',
    (tester) async {
      final service = _FakeWardrobe(items: _mix({'tops': 3}));
      await _pump(tester, service, const WardrobeSetupScreen());
      // Womenswear (the default): 14 + the Dresses row's 2.
      expect(find.text('3/16'), findsOneWidget);
      expect(find.text('3/5'), findsOneWidget); // tops row
      expect(find.text('Continue with starter wardrobe'), findsOneWidget);
      expect(_continueEnabled(tester), isFalse); // no bottoms yet

      final container = ProviderScope.containerOf(
        tester.element(find.byType(WardrobeSetupScreen)),
      );
      // The minimum (2 tops + 2 bottoms): Continue, with the starter still on
      // offer.
      service.items = _mix({'tops': 3, 'bottoms': 2});
      container.invalidate(seedWardrobeProvider);
      await tester.pumpAndSettle();
      expect(_continueEnabled(tester), isTrue);
      expect(find.text('Continue with starter wardrobe'), findsOneWidget);

      service.items = _mix({
        'tops': 5,
        'bottoms': 4,
        'shoes': 3,
        'outerwear': 2,
        'dresses': 2,
      });
      container.invalidate(seedWardrobeProvider);
      await tester.pumpAndSettle();
      expect(find.text('16/16'), findsOneWidget);
      expect(_continueEnabled(tester), isTrue);
      expect(find.text('Continue with starter wardrobe'), findsNothing);
    },
  );

  testWidgets('Add an item needs a name and a category before it saves', (
    tester,
  ) async {
    final service = _FakeWardrobe();
    await _pump(tester, service, const SeedAddItemScreen());

    await tester.tap(find.text('Save item'));
    await tester.pumpAndSettle();
    expect(
      find.text('Please add an item name and select a category.'),
      findsOneWidget,
    );
    expect(find.text('Name is required'), findsOneWidget);
    expect(find.text('Select a category'), findsOneWidget);
    expect(service.created, isEmpty);

    await tester.enterText(find.byType(TextField).first, 'Silk Midi Dress');
    await tester.tap(find.text('Dresses'));
    await tester.pumpAndSettle();
    final rust = find.bySemanticsLabel('Rust');
    await tester.ensureVisible(rust);
    await tester.pumpAndSettle();
    await tester.tap(rust);
    await tester.pumpAndSettle();
    expect(service.created, isEmpty);
    await tester.tap(find.text('Save item'));
    await tester.pumpAndSettle();

    expect(service.created.single.name, 'Silk Midi Dress');
    expect(service.created.single.category, 'dresses');
    expect(service.created.single.colorName, 'rust');
    expect(service.created.single.addedVia, 'manual');
    expect(find.text('home'), findsOneWidget); // popped
  });

  testWidgets('a batch photo is scanned, then saved as it lands', (
    tester,
  ) async {
    final service = _FakeWardrobe(
      detection: const ScanDetection(
        category: 'tops',
        subcategory: 'oxford shirt',
        color: 'white',
        pattern: 'solid',
        formality: 'smart_casual',
        confidence: 96,
      ),
    );
    await _pump(
      tester,
      service,
      SeedBatchScreen(initial: [XFile('/no/such/shirt.jpg')]),
    );

    expect(service.scans, 1);
    expect(service.created.single.addedVia, 'batch_upload');
    expect(service.created.single.name, 'White Oxford Shirt');
    expect(find.text('IMPORTED WARDROBE (1)'), findsOneWidget);
    expect(find.text('1 Auto-Categorized'), findsOneWidget);
    expect(find.text('Add 2 more to continue'), findsOneWidget);
  });

  testWidgets('a likely duplicate waits instead of saving', (tester) async {
    final service = _FakeWardrobe(
      items: [
        _item(
          'a',
          'tops',
          name: 'White Oxford Shirt',
          color: 'white',
          subcategory: 'oxford shirt',
        ),
      ],
      detection: const ScanDetection(
        category: 'tops',
        subcategory: 'Oxford Shirt',
        color: 'White',
        pattern: 'solid',
        formality: 'smart_casual',
        confidence: 96,
      ),
    );
    await _pump(
      tester,
      service,
      SeedBatchScreen(initial: [XFile('/no/such/shirt.jpg')]),
    );

    expect(service.created, isEmpty);
    expect(find.text('Duplicate'), findsOneWidget);
    expect(find.text('Duplicate item detected'), findsOneWidget);

    // "Keep Both" saves it anyway.
    await tester.tap(find.text('Keep Both'));
    await tester.pumpAndSettle();
    expect(service.created, hasLength(1));
  });
}
