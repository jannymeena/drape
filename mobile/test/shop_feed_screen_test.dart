import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/profile/models/profile_hub.dart';
import 'package:mobile/modules/profile/profile_hub_service.dart';
import 'package:mobile/modules/shop/models/browse.dart';
import 'package:mobile/modules/shop/screens/shop_feed_screen.dart';
import 'package:mobile/modules/shop/shop_browse_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

BrowseProduct _p(String id, String name, {int? match, String? reason}) =>
    BrowseProduct(
      id: id,
      name: name,
      brand: 'boohoo',
      category: 'tops',
      priceCents: 2400,
      currency: 'USD',
      imageUrl: '',
      productUrl: '',
      retailer: 'boohoo',
      match: match,
      reason: reason,
    );

/// A controller that never touches the network: it shows [initial].
class _Fake extends ShopBrowseController {
  _Fake(super.ref, this.initial);

  final ShopBrowseState initial;

  @override
  Future<void> load() async => state = initial;
}

Future<void> _pump(WidgetTester tester, ShopBrowseState s) async {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        shopBrowseProvider.overrideWith((ref) => _Fake(ref, s)),
        profileHubProvider.overrideWith(
          (ref) => Future<ProfileHub>.error('offline'),
        ),
      ],
      child: const MaterialApp(home: ShopFeedScreen()),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  // No catalogue kept from an earlier visit: the first load runs.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'the shop: For you and curated essentials; no gap card, no Buy or Don’t Buy, no commission note',
    (tester) async {
      await _pump(
        tester,
        ShopBrowseState(
          loading: false,
          browse: ShopBrowse(
            results: [
              _p('1', 'boohoo Women\'s Ribbed Top | white'),
              _p('2', 'Linen Shirt'),
            ],
            total: 2,
            filtersActive: 0,
            gap: const BrowseGap(
              category: 'outerwear',
              phrase: 'a neutral tailored outer layer',
              pairsWith: 9,
            ),
            forYou: [_p('3', 'Wool Blazer', match: 94)],
          ),
        ),
      );
      expect(find.textContaining('Gap Analyzer'), findsNothing);
      expect(find.text('Buy or Don’t Buy'), findsNothing);
      expect(find.textContaining('may earn a commission'), findsNothing);
      expect(find.text('94% Match'), findsOneWidget);
      expect(find.text('Curated essentials'), findsOneWidget);
      expect(find.text('Showing 2 results'), findsOneWidget);
      expect(find.text('Ribbed Top'), findsOneWidget);
      expect(
        find.text('Deals on things you need'),
        findsNothing,
      ); // nothing on sale
    },
  );

  testWidgets('no matches offers clearing and your palette', (tester) async {
    await _pump(
      tester,
      ShopBrowseState(
        loading: false,
        filters: const ShopFilters(
          categories: {'outerwear'},
          colours: {'emerald'},
          priceMax: 50,
        ),
        browse: ShopBrowse(
          results: const [],
          total: 0,
          filtersActive: 3,
          popular: [_p('9', 'Moss Felt Trench', reason: 'In your palette')],
        ),
      ),
    );
    expect(find.text('No matches for those filters'), findsOneWidget);
    expect(
      find.textContaining('outerwear in emerald under \$50'),
      findsOneWidget,
    );
    expect(find.text('Clear Filters'), findsOneWidget);
    expect(find.text('POPULAR IN YOUR PALETTE'), findsOneWidget);
    expect(find.text('Moss Felt Trench'), findsOneWidget);
  });

  testWidgets('offline shows the saved items kept on the phone', (
    tester,
  ) async {
    await _pump(
      tester,
      ShopBrowseState(
        loading: false,
        offline: true,
        saved: [_p('5', 'Ventus Wool Blazer')],
      ),
    );
    expect(find.text('Shop is taking a break.'), findsOneWidget);
    expect(find.text('Check Connection'), findsOneWidget);
    expect(find.text('1 available offline'), findsOneWidget);
    expect(find.text('Cached'), findsOneWidget);
  });
}
