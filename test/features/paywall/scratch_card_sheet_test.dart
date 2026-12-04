import 'package:faithlock/features/paywall/models/scratch_card.dart';
import 'package:faithlock/features/paywall/widgets/scratch_card_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  testWidgets('renders, and Reveal settles a ticket under Reduce Motion',
      (tester) async {
    final events = <String>[];
    await tester.pumpWidget(GetMaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
        child: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ScratchCardSheet(
              card: ScratchCard.make(promoPercent: 50, introWeek: true)!,
              titleOf: (p) => p.name,
              termsOf: (p) => 'terms',
              onEvent: (e, _) => events.add(e),
            ),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(events, ['scratch_card_viewed']);
    await tester.tap(find.text('scratch_reveal'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    // Either a result (won) or the next ticket is on its way.
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}
