import 'package:chessever/web/web_black_friday_offer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sidebar returns to Get Premium at the website cutoff', (
    tester,
  ) async {
    final cutoff = DateTime.utc(2026, 12, 2, 5, 59);
    var now = cutoff.subtract(const Duration(seconds: 1));

    Widget sidebar() => Directionality(
      textDirection: TextDirection.ltr,
      child: WebBlackFridayOffer(
        now: () => now,
        builder: (active) => Text(active ? '40% off' : 'Get Premium'),
      ),
    );

    await tester.pumpWidget(sidebar());
    expect(find.text('40% off'), findsOneWidget);

    now = cutoff;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Get Premium'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(sidebar());
    expect(find.text('Get Premium'), findsOneWidget);
  });
}
