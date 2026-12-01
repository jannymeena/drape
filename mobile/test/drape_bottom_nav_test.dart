import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/shared/widgets/drape_bottom_nav.dart';

void main() {
  testWidgets('five tabs, Stylist in the middle', (tester) async {
    DrapeNavDestination? tapped;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: DrapeBottomNav(
            current: DrapeNavDestination.today,
            onSelected: (d) => tapped = d,
          ),
        ),
      ),
    );

    final labels = ['Today', 'Wardrobe', 'Stylist', 'Shop', 'Profile'];
    final xs = [for (final l in labels) tester.getCenter(find.text(l)).dx];
    expect(xs, orderedEquals([...xs]..sort()), reason: 'left-to-right order');
    // The enum order is the shell's branch order.
    expect(DrapeNavDestination.values.map((d) => d.name), [
      'today',
      'wardrobe',
      'stylist',
      'shop',
      'profile',
    ]);

    await tester.tap(find.text('Stylist'));
    expect(tapped, DrapeNavDestination.stylist);
  });

  // A 34pt home-indicator inset (iPhone): iOS keeps 60% of it under a 64pt
  // bar; Android takes its whole inset under the 72dp bar.
  for (final (platform, expected) in [
    (
      TargetPlatform.iOS,
      DrapeBottomNav.iosHeight + 34 * DrapeBottomNav.iosInsetShare,
    ),
    (TargetPlatform.android, DrapeBottomNav.height + 34),
  ]) {
    testWidgets('bar height on ${platform.name} with a 34pt inset', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.viewPadding = const FakeViewPadding(bottom: 34);
      tester.view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
            bottomNavigationBar: DrapeBottomNav(
              current: DrapeNavDestination.today,
              onSelected: (_) {},
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(DrapeBottomNav)).height,
        closeTo(expected, 0.01),
      );
    });
  }
}
