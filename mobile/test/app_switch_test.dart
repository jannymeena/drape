import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/shared/theme/app_palette.dart';
import 'package:mobile/shared/widgets/app_switch.dart';

Color _track(WidgetTester tester) =>
    (tester.widget<AnimatedContainer>(find.byType(AnimatedContainer)).decoration!
            as BoxDecoration)
        .color!;

void main() {
  testWidgets('48×24 pill: espresso on, sand off; a tap flips it', (
    tester,
  ) async {
    var value = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => AppSwitch(
                value: value,
                onChanged: (v) => setState(() => value = v),
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(AnimatedContainer)), const Size(48, 24));
    expect(_track(tester), AppPalette.light.sand);

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();
    expect(value, isTrue);
    expect(_track(tester), AppPalette.light.espressoDark);
  });

  testWidgets('no onChanged: taps do nothing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: AppSwitch(value: true, onChanged: null)),
        ),
      ),
    );
    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();
    expect(_track(tester), AppPalette.light.espressoDark);
  });
}
