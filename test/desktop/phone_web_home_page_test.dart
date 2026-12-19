import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  Widget home(ProviderContainer container) => UncontrolledProviderScope(
    container: container,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(390, 800)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: PhoneWebHome(
          space: const Text('space page'),
          today: const Text('today page'),
          discovery: const Text('discovery page'),
          onTodayTop: () {},
          onSearch: () {},
          dockBuilder: (_) => const SizedBox.shrink(),
        ),
      ),
    ),
  );

  testWidgets('a Discovery arrival opens phone Home on Discovery', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(phoneHomePageProvider.notifier).state =
        PhoneHomePage.discovery;
    await tester.pumpWidget(home(container));
    await tester.pump();
    expect(find.text('discovery page'), findsOneWidget);
    expect(find.text('today page'), findsNothing);

    // Back to Today from history moves the pages.
    container.read(phoneHomePageProvider.notifier).state = PhoneHomePage.today;
    await tester.pump();
    await tester.pump();
    expect(find.text('today page'), findsOneWidget);
    expect(find.text('discovery page'), findsNothing);
  });

  testWidgets('choosing a Home page reports it for the address', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(home(container));
    await tester.pump();
    expect(find.text('today page'), findsOneWidget);
    expect(container.read(phoneHomePageProvider), PhoneHomePage.today);

    await tester.tap(find.text('Discovery'));
    await tester.pumpAndSettle();
    expect(find.text('discovery page'), findsOneWidget);
    expect(container.read(phoneHomePageProvider), PhoneHomePage.discovery);
  });
}
