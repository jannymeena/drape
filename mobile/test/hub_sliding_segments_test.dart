import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/profile/widgets/hub_widgets.dart';

void main() {
  const options = [('auto', 'System'), ('light', 'Light'), ('dark', 'Dark')];

  Widget host({
    required String selected,
    required Future<bool> Function(String) onSelected,
  }) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 308,
          child: HubSlidingSegments(
            options: options,
            selected: selected,
            onSelected: onSelected,
            height: 40,
            inset: 4,
            radius: 12,
          ),
        ),
      ),
    ),
  );

  // The thumb's left edge: 0, 100 or 200 across the 300px track.
  double thumbLeft(WidgetTester tester) =>
      tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned)).left!;

  testWidgets('the thumb slides to the tapped option at once', (tester) async {
    final saved = <String>[];
    await tester.pumpWidget(
      host(
        selected: 'auto',
        onSelected: (v) async {
          saved.add(v);
          return true;
        },
      ),
    );
    expect(thumbLeft(tester), 0);

    await tester.tap(find.text('Dark'));
    await tester.pump();
    expect(thumbLeft(tester), 200); // before the save comes back
    expect(saved, ['dark']);
  });

  testWidgets('a failed save slides the thumb back', (tester) async {
    await tester.pumpWidget(
      host(selected: 'auto', onSelected: (_) async => false),
    );
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(thumbLeft(tester), 0);
  });

  testWidgets('a new saved value moves the thumb', (tester) async {
    Future<bool> ok(String _) async => true;
    await tester.pumpWidget(host(selected: 'auto', onSelected: ok));
    await tester.pumpWidget(host(selected: 'light', onSelected: ok));
    expect(thumbLeft(tester), 100);
  });
}
