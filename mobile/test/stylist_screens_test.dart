import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/modules/profile/models/profile_hub.dart';
import 'package:mobile/modules/profile/profile_hub_service.dart';
import 'package:mobile/modules/stylist/chat_controller.dart';
import 'package:mobile/modules/stylist/models/stylist.dart';
import 'package:mobile/modules/stylist/screens/buy_or_skip_screen.dart';
import 'package:mobile/modules/stylist/screens/gap_analyzer_screen.dart';
import 'package:mobile/modules/stylist/screens/stylist_chat_screen.dart';
import 'package:mobile/modules/stylist/screens/stylist_screen.dart';
import 'package:mobile/modules/stylist/stylist_service.dart';
import 'package:mobile/modules/wardrobe/image_pick.dart';
import 'package:mobile/modules/wardrobe/models/wardrobe_mutations.dart';
import 'package:mobile/modules/wardrobe/wardrobe_service.dart';
import 'package:mobile/shared/models/api_error.dart';

Map<String, dynamic> _usage(int used, int limit) => {
  'used': used,
  'limit': limit,
  'remaining': limit - used,
  'percentage': used / limit * 100,
};

ChatConversation _answer() => ChatConversation.fromJson({
  'id': 'c1',
  'title': 'Friday dinner',
  'updated_at': '2026-11-30T00:00:00Z',
  'usage': _usage(3, 25),
  'messages': [
    {'role': 'user', 'content': 'What should I wear to dinner on Friday?'},
    {
      'role': 'assistant',
      'content': 'Friday looks cool and dry.',
      'follow_ups': ['Make it dressier', 'Swap the shoes'],
      'outfits': [
        {
          'name': 'Tailored Camel & Knit',
          'tag': 'Dinner casual',
          'note': 'Classic warmth.',
          'items': [
            {
              'item_id': 'i1',
              'name': 'Coat',
              'category': 'outerwear',
              'subcategory': 'coat',
            },
            {
              'item_id': 'i2',
              'name': 'Knit',
              'category': 'tops',
              'subcategory': 'knit',
            },
            {
              'item_id': 'i3',
              'name': 'Trousers',
              'category': 'bottoms',
              'subcategory': 'trousers',
            },
            {
              'item_id': 'i4',
              'name': 'Boots',
              'category': 'shoes',
              'subcategory': 'boots',
            },
          ],
        },
      ],
    },
  ],
});

class _Service extends StylistService {
  _Service({this.failWith}) : super(Dio());

  ApiException? failWith;
  final asked = <String>[];
  final worn = <(int, int)>[];

  @override
  Future<StylistHome> home() async => StylistHome.fromJson({
    'first_name': 'Kugan',
    'wardrobe_count': 24,
    'has_measurements': true,
    'palette': 'Earth tones',
    'prompts': [
      {'kind': 'occasion', 'text': 'What should I wear to dinner on Friday?'},
      {'kind': 'outfits', 'text': 'Build me 3 outfits around my camel coat'},
      {'kind': 'gaps', 'text': "What's missing from my wardrobe?"},
      {'kind': 'buy', 'text': 'Is a camel coat worth buying?'},
    ],
    'tip': {
      'title': 'The 70/30 Palette Balance',
      'body': 'Anchor with warm neutrals.',
    },
    'chats': _usage(3, 25),
    'buy_checks': _usage(2, 5),
    'is_pro': false,
  });

  @override
  Future<ChatConversation> ask(
    String question, {
    String? conversationId,
    PickedImage? photo,
    double? lat,
    double? lon,
  }) async {
    asked.add(question);
    final f = failWith;
    if (f != null) throw f;
    return _answer();
  }

  @override
  Future<String> wear(String conversationId, int index, int outfit) async {
    worn.add((index, outfit));
    return 'o1';
  }

  @override
  Future<GapAnalyzer> gapAnalyzer() async => GapAnalyzer.fromJson({
    'ready': true,
    'item_count': 24,
    'min_items': 10,
    'score': 72,
    'score_after': 89,
    'key_pieces': 3,
    'hidden_gaps': 2,
    'gaps': [
      {
        'category': 'outerwear',
        'label': 'Outerwear',
        'title': 'A neutral tailored outer layer',
        'reason': 'Pairs with 9 of your tops and bottoms.',
        'priority': 'high',
        'have': 0,
        'recommended': 2,
        'outfits_unlocked': 14,
      },
    ],
    'plenty': [
      {'label': 'Knitwear', 'count': 7},
    ],
  });

  @override
  Future<BuyCheckHistory> buyCheckHistory() async => BuyCheckHistory.fromJson({
    'usage': _usage(2, 5),
    'checks': [
      {
        'id': 'b1',
        'verdict': 'buy',
        'score': 88,
        'fit_reason': '',
        'value_reason': '',
        'gap_reason': 'Matches 8 wardrobe staples',
        'created_at': '2026-11-29T00:00:00Z',
        'product_name': 'Totême Wool Coat',
      },
      {
        'id': 'b2',
        'verdict': 'dont_buy',
        'score': 30,
        'fit_reason': '',
        'value_reason': '',
        'gap_reason': 'Clashes with current shoes',
        'created_at': '2026-11-27T00:00:00Z',
        'product_name': 'Silk Slip Dress',
      },
    ],
  });
}

Future<void> _pump(WidgetTester tester, Widget screen, _Service service) async {
  tester.view.physicalSize = const Size(1200, 5000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        stylistServiceProvider.overrideWithValue(service),
        chatLocationProvider.overrideWithValue(() async => null),
        // The top bar's photo stays off the network.
        profileHubProvider.overrideWith(
          (ref) => Completer<ProfileHub>().future,
        ),
        wardrobeCapacityProvider.overrideWith(
          (ref) async =>
              const WardrobeCapacity(used: 24, isPro: false, visibleTotal: 24),
        ),
      ],
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  // Nothing kept on the phone from an earlier visit: the home is fetched.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the Stylist home: greeting, what it uses, prompts, tools, tip', (
    tester,
  ) async {
    await _pump(tester, const StylistScreen(), _Service());
    expect(find.text('Hi Kugan, I’m your Zoura stylist.'), findsOneWidget);
    // No "Curated prompts" note and no notifications bell on the Stylist.
    expect(find.text('Curated prompts'), findsNothing);
    expect(find.byIcon(Icons.notifications_none), findsNothing);
    expect(find.byTooltip('Chat history'), findsOneWidget);
    expect(find.text('24 wardrobe items'), findsOneWidget);
    expect(find.text('Your measurements'), findsOneWidget);
    expect(find.text('Earth tones'), findsOneWidget);
    expect(
      find.text('Build me 3 outfits around my camel coat'),
      findsOneWidget,
    );
    expect(find.text('Gap Analyzer'), findsOneWidget);
    expect(find.text('Buy or Skip'), findsOneWidget);
    expect(find.text('3 free this week'), findsOneWidget);
    expect(find.text('22 of 25 chats left this week'), findsOneWidget);
    expect(find.text('The 70/30 Palette Balance'), findsOneWidget);
    expect(find.text('Ask your stylist…'), findsOneWidget);
  });

  testWidgets('a chat answer shows the outfit, Wear This and follow-ups', (
    tester,
  ) async {
    final service = _Service();
    await _pump(
      tester,
      const StylistChatScreen(
        args: StylistChatArgs(
          question: 'What should I wear to dinner on Friday?',
        ),
      ),
      service,
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(service.asked, ['What should I wear to dinner on Friday?']);
    expect(find.text('Friday looks cool and dry.'), findsOneWidget);
    expect(find.text('Tailored Camel & Knit'), findsOneWidget);
    for (final label in ['COAT', 'KNIT', 'TROUSERS', 'BOOTS']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('DINNER CASUAL'), findsOneWidget);
    expect(find.text('22 of 25 chats left'), findsOneWidget);
    expect(find.text('Make it dressier'), findsOneWidget);

    await tester.tap(find.text('Wear This'));
    await tester.pump();
    expect(service.worn, [(1, 0)]);
    expect(find.text('Wearing today'), findsOneWidget);

    // A follow-up chip asks it.
    await tester.tap(find.text('Swap the shoes'));
    await tester.pump();
    expect(service.asked.last, 'Swap the shoes');
    await tester.pump(const Duration(seconds: 5)); // let the toast go
  });

  testWidgets('a failed send keeps the question and offers Try Again', (
    tester,
  ) async {
    final service = _Service(
      failWith: const ApiException(
        code: 'network',
        message: "Can't reach Zoura.",
      ),
    );
    await _pump(
      tester,
      const StylistChatScreen(args: StylistChatArgs(question: 'Friday?')),
      service,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Connection interrupted'), findsOneWidget);
    expect(find.text('Friday?'), findsOneWidget);
    expect(find.text('Not sent · saved'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);

    service.failWith = null;
    await tester.tap(find.text('Try Again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(service.asked, ['Friday?', 'Friday?']);
    expect(find.text('Connection interrupted'), findsNothing);
    expect(find.text('Tailored Camel & Knit'), findsOneWidget);
  });

  testWidgets('out of chats: the limit card replaces the ask bar', (
    tester,
  ) async {
    final service = _Service(
      failWith: const ApiException(
        code: 'limit_reached',
        message: 'x',
        statusCode: 429,
      ),
    );
    await _pump(
      tester,
      const StylistChatScreen(args: StylistChatArgs(question: 'Friday?')),
      service,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text("You've used this week's chats"), findsOneWidget);
    expect(find.text('Ask a follow-up…'), findsNothing);
    expect(find.text('Ask your stylist…'), findsNothing);
  });

  testWidgets('Gap Analyzer: score, gaps, the locked rest and plenty of', (
    tester,
  ) async {
    await _pump(tester, const GapAnalyzerScreen(), _Service());
    expect(find.text('72'), findsOneWidget);
    expect(find.text('Wardrobe versatility'), findsOneWidget);
    expect(
      find.text('89%', findRichText: true),
      findsNothing,
    ); // inside a sentence
    expect(
      find.textContaining('lifts versatility to', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('3 GAPS IDENTIFIED'), findsOneWidget);
    expect(find.text('A neutral tailored outer layer'), findsOneWidget);
    expect(find.text('HIGH PRIORITY'), findsOneWidget);
    expect(find.text('+14 potential outfits'), findsOneWidget);
    expect(
      find.text('2 more gaps found. Zoura Pro shows the full analysis.'),
      findsOneWidget,
    );
    expect(find.text('Knitwear (7)'), findsOneWidget);
  });

  testWidgets('Buy or Skip: ways in and recent verdicts', (tester) async {
    await _pump(tester, const BuyOrSkipScreen(), _Service());
    expect(find.text('Thinking of buying something?'), findsOneWidget);
    expect(find.text('Upload or snap a photo'), findsOneWidget);
    expect(find.text('Paste a product link'), findsOneWidget);
    expect(find.text('Scan a barcode'), findsOneWidget);
    expect(find.text('3 free this week'), findsOneWidget);
    expect(find.text('Totême Wool Coat'), findsOneWidget);
    expect(find.text('BUY'), findsOneWidget);
    expect(find.text('SKIP'), findsOneWidget);
    expect(find.text('Nothing evaluated yet'), findsNothing);
  });
}
