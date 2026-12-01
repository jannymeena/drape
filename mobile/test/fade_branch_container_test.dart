import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/shared/widgets/main_shell_scaffold.dart';

/// A tab with its own state (a counter), so a rebuild would show.
class _Tab extends StatefulWidget {
  const _Tab(this.name);

  final String name;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  var taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => taps++),
    child: ColoredBox(
      color: Colors.white,
      child: Center(child: Text('${widget.name} $taps')),
    ),
  );
}

Widget _host(int index) => MaterialApp(
  home: FadeBranchContainer(
    currentIndex: index,
    children: const [_Tab('today'), _Tab('wardrobe')],
  ),
);

/// Whether [text] is painted: under no offstage [Offstage].
bool _onstage(WidgetTester tester, String text) => tester
    .widgetList<Offstage>(
      find.ancestor(
        of: find.text(text, skipOffstage: false),
        matching: find.byType(Offstage, skipOffstage: false),
      ),
    )
    .every((o) => !o.offstage);

double _opacityOf(WidgetTester tester, String text) => tester
    .widget<FadeTransition>(
      find
          .ancestor(of: find.text(text), matching: find.byType(FadeTransition))
          .first,
    )
    .opacity
    .value;

void main() {
  testWidgets('a switch crossfades: the old tab stays under the new one', (
    tester,
  ) async {
    await tester.pumpWidget(_host(0));
    await tester.tap(find.text('today 0'));
    await tester.pump();
    expect(find.text('today 1'), findsOneWidget);

    await tester.pumpWidget(_host(1));
    await tester.pump(FadeBranchContainer.duration ~/ 2);
    // Mid-fade: both painted, the new one on top and partly faded in.
    expect(_onstage(tester, 'today 1'), isTrue);
    expect(_onstage(tester, 'wardrobe 0'), isTrue);
    final mid = _opacityOf(tester, 'wardrobe 0');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));
    // Taps reach the new tab only.
    await tester.tap(find.text('wardrobe 0'));
    await tester.pump();
    expect(find.text('wardrobe 1'), findsOneWidget);
    expect(find.text('today 1'), findsOneWidget);

    await tester.pumpAndSettle();
    // Done: the old tab is offstage, its state kept.
    expect(_onstage(tester, 'today 1'), isFalse);
    expect(_opacityOf(tester, 'wardrobe 1'), 1);

    await tester.pumpWidget(_host(0));
    await tester.pumpAndSettle();
    expect(find.text('today 1'), findsOneWidget); // state survived
    expect(_onstage(tester, 'wardrobe 1'), isFalse);
  });
}
