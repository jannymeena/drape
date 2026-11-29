import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/wardrobe/widgets/add_to_wardrobe_chooser.dart';
import 'package:mobile/shared/widgets/app_bottom_sheet.dart';

/// The "How would you like to add?" sheet: the chooser renders as the body of
/// an [AppBottomSheet] (which owns the title and scrolling) and reports the
/// tapped choice.
void main() {
  testWidgets('renders in an AppBottomSheet and reports the tapped choice',
      (tester) async {
    AddToWardrobeChoice? picked;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => AppBottomSheet.show<void>(
                context,
                builder: (_) => AppBottomSheet(
                  title: AddToWardrobeChooser.title,
                  child: AddToWardrobeChooser(onChoice: (c) => picked = c),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('How would you like to add?'), findsOneWidget);
    expect(find.text('Upload Photos'), findsOneWidget);
    expect(find.text('Scan New Item'), findsOneWidget);
    expect(find.text('Add Manually'), findsOneWidget);
    expect(find.text('Private to you'), findsNothing);

    await tester.tap(find.text('Scan New Item'));
    expect(picked, AddToWardrobeChoice.scan);
  });
}
