import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/shared/widgets/sub_page_app_bar.dart';

void main() {
  testWidgets('a Flutter AppBar: back, bold left title, actions', (t) async {
    var backs = 0;
    var shares = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: SubPageAppBar(
            title: 'Wishlist',
            onBack: () => backs++,
            actions: [
              IconButton(
                icon: const Icon(Icons.ios_share),
                onPressed: () => shares++,
              ),
            ],
          ),
        ),
      ),
    );
    final bar = t.widget<AppBar>(find.byType(AppBar));
    expect(bar.centerTitle, isFalse);
    expect(bar.scrolledUnderElevation, 0);
    final title = t.widget<Text>(find.text('Wishlist'));
    expect(title.style!.fontWeight, FontWeight.w700);
    expect(find.text('ZOURA'), findsNothing);

    await t.tap(find.byTooltip('Back'));
    await t.tap(find.byIcon(Icons.ios_share));
    expect((backs, shares), (1, 1));
  });

  testWidgets('inside a page column it skips the status-bar padding', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [SubPageAppBar(title: 'FAQs', primary: false)],
          ),
        ),
      ),
    );
    expect(t.widget<AppBar>(find.byType(AppBar)).primary, isFalse);
    expect(t.getSize(find.byType(AppBar)).height, kToolbarHeight);
  });
}
