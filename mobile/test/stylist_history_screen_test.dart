import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/stylist/models/stylist.dart';
import 'package:mobile/modules/stylist/screens/stylist_history_screen.dart';
import 'package:mobile/modules/stylist/stylist_service.dart';

ChatConversation _chat(String id, String title, int answered) =>
    ChatConversation.fromJson({
      'id': id,
      'title': title,
      'updated_at': DateTime.now()
          .subtract(const Duration(hours: 2))
          .toUtc()
          .toIso8601String(),
      'messages': [
        for (var i = 0; i < answered; i++) ...[
          {'role': 'user', 'content': 'Question $i'},
          {'role': 'assistant', 'content': 'Answer $i'},
        ],
      ],
    });

void main() {
  testWidgets('each card shows how many chats it used', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatHistoryProvider.overrideWith(
            (ref) => Stream.value([
              _chat('a', 'Dinner on Friday', 1),
              _chat('b', 'Rainy day layers', 3),
            ]),
          ),
        ],
        child: const MaterialApp(home: StylistHistoryScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('1 chat'), findsOneWidget);
    expect(find.text('3 chats'), findsOneWidget);
    expect(find.text('2h ago'), findsNWidgets(2));
  });

  test('a question that got no answer uses no chat', () {
    final c = ChatConversation.fromJson({
      'id': 'x',
      'title': 't',
      'updated_at': '2026-11-30T14:00:00Z',
      'messages': [
        {'role': 'user', 'content': 'Q1'},
        {'role': 'assistant', 'content': 'A1'},
        {'role': 'user', 'content': 'Q2'},
      ],
    });
    expect(c.chatsUsed, 1);
  });
}
