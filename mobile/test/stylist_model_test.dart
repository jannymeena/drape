import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/stylist/models/stylist.dart';
import 'package:mobile/modules/stylist/screens/buy_check_link_screen.dart';

Map<String, dynamic> _usage(int used, int limit) => {
  'used': used,
  'limit': limit,
  'remaining': limit - used,
  'percentage': used / limit * 100,
};

void main() {
  test('a chat answer parses outfits, looks, follow-ups and weather', () {
    final c = ChatConversation.fromJson({
      'id': 'c1',
      'title': 'Friday dinner',
      'updated_at': '2026-11-30T00:00:00Z',
      'usage': _usage(3, 25),
      'weather_attribution': {
        'service_name': 'Apple Weather',
        'logo_light_url': 'l',
        'logo_dark_url': 'd',
        'legal_url': 'u',
      },
      'messages': [
        {'role': 'user', 'content': 'Friday?', 'photo': true},
        {
          'role': 'assistant',
          'content': 'Cool and dry.',
          'weather': {'temp_c': 14.2, 'feels_like_c': 13, 'condition': 'Clear'},
          'feedback': 'up',
          'follow_ups': ['Make it dressier'],
          'outfits': [
            {
              'name': 'Tailored Camel & Knit',
              'tag': 'Dinner casual',
              'note': 'Warm.',
              'outfit_id': null,
              'saved': false,
              'worn': false,
              'items': [
                {
                  'item_id': 'i1',
                  'name': 'Coat',
                  'category': 'outerwear',
                  'subcategory': 'coat',
                },
                {'item_id': 'i2', 'name': 'Jeans', 'category': 'bottoms'},
              ],
            },
          ],
          'looks': [
            {
              'name': 'Garden Party',
              'note': '',
              'total_price_cents': 26300,
              'items': [
                {
                  'product_id': 'p1',
                  'name': 'Shirt',
                  'brand': 'Everlane',
                  'category': 'tops',
                  'price_cents': 6800,
                  'currency': 'CAD',
                  'image_url': '',
                  'product_url': 'https://x',
                  'retailer': 'Everlane',
                },
              ],
            },
          ],
        },
      ],
    });
    expect(c.usage!.remaining, 22);
    expect(c.weatherAttribution!.serviceName, 'Apple Weather');
    expect(c.messages.first.photo, isTrue);
    final a = c.messages.last;
    expect(a.isUser, isFalse);
    expect(a.feedback, 'up');
    expect(a.weather!.tempC, 14.2);
    expect(a.followUps, ['Make it dressier']);
    final outfit = a.outfits.single;
    expect(outfit.items.map((i) => i.label), ['COAT', 'BOTTOMS']);
    expect(outfit.copyWith(worn: true).worn, isTrue);
    expect(a.looks.single.totalLabel, '~\$263');
  });

  test('an old answer without outfits or follow-ups still parses', () {
    final m = ChatMessage.fromJson({
      'role': 'assistant',
      'content': 'Old answer',
      'outfits': null,
      'looks': null,
      'suggestions': [
        {'name': 'Shirt', 'category': 'tops', 'reason': 'r'},
      ],
    });
    expect(m.outfits, isEmpty);
    expect(m.looks, isEmpty);
    expect(m.followUps, isEmpty);
    expect(m.copyWith(feedback: () => 'down').feedback, 'down');
  });

  test('a link buy check keeps the shop photo and price', () {
    final b = BuyCheck.fromJson({
      'id': 'b1',
      'verdict': 'dont_buy',
      'score': 34,
      'fit_reason': '',
      'value_reason': 'Pricey.',
      'gap_reason': 'You own three.',
      'created_at': '2026-11-30T00:00:00Z',
      'product_name': 'Silk Slip Dress',
      'source': 'link',
      'image_url': 'https://shop/x.jpg',
      'price_cents': 12900,
      'currency': 'CAD',
      'retailer': 'shop.example',
    });
    expect(b.isBuy, isFalse);
    expect(b.summary, 'You own three.');
    expect(b.source, 'link');
    expect(b.priceCents, 12900);
  });

  test('the gap analyzer parses both states', () {
    final notYet = GapAnalyzer.fromJson({
      'ready': false,
      'item_count': 4,
      'min_items': 10,
      'needed_hint': 'bottoms, footwear',
      'samples': [
        {'label': 'Tops', 'image_url': null},
      ],
    });
    expect(notYet.ready, isFalse);
    expect(notYet.samples.single.label, 'Tops');

    final ready = GapAnalyzer.fromJson({
      'ready': true,
      'item_count': 11,
      'min_items': 10,
      'score': 72,
      'score_after': 89,
      'key_pieces': 2,
      'hidden_gaps': 1,
      'gaps': [
        {
          'category': 'outerwear',
          'label': 'Outerwear',
          'title': 'A neutral tailored outer layer',
          'reason': 'Pairs with 9 of your tops and bottoms.',
          'priority': 'high',
          'have': 0,
          'recommended': 2,
          'outfits_unlocked': 20,
          'image_url': 'https://img',
        },
      ],
      'plenty': [
        {'label': 'Tops', 'count': 5},
      ],
    });
    expect(ready.score, 72);
    expect(ready.gaps.single.priority, 'high');
    expect(ready.plenty.single, ('Tops', 5));
  });

  test('allowance line: free users see what is left, Pro sees nothing', () {
    final c = UsageCounters.fromJson(_usage(23, 25));
    expect(allowanceLeft(c, noun: 'chats'), '2 of 25 chats left this week');
    expect(allowanceLeft(c, noun: 'chats', isPro: true), isNull);
    final pro = UsageCounters.fromJson(_usage(0, 1000000000));
    expect(allowanceLeft(pro, noun: 'chats'), isNull);
  });

  test('product links: bare domains get https, junk is refused', () {
    expect(
      validProductLink('shop.example.com/p/1'),
      'https://shop.example.com/p/1',
    );
    expect(validProductLink('https://a.co/x'), 'https://a.co/x');
    expect(validProductLink('not a link'), isNull);
    expect(validProductLink('localhost'), isNull);
    expect(validProductLink(''), isNull);
  });
}
