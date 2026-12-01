import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/shared/widgets/scroll_to_top_button.dart';

void main() {
  testWidgets('shows once scrolled down, and glides back to the top', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          floatingActionButton: ScrollToTopButton(controller: scroll),
          body: ListView(
            controller: scroll,
            children: [
              for (var i = 0; i < 100; i++)
                SizedBox(height: 80, child: Text('Row $i')),
            ],
          ),
        ),
      ),
    );

    double opacity() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byType(FloatingActionButton),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;

    // At the top: hidden.
    expect(opacity(), 0);

    scroll.jumpTo(2000);
    await tester.pumpAndSettle();
    expect(opacity(), 1);

    await tester.tap(find.byTooltip('Back to top'));
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(opacity(), 0);
  });
}
