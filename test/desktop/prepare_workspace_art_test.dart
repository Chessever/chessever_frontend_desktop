import 'package:chessever/desktop/widgets/prepare_workspace_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

Widget _wrap(Widget child, {Size size = const Size(900, 700)}) {
  return MaterialApp(
    home: FTheme(
      data: FThemes.zinc.dark,
      child: Scaffold(
        body: SizedBox(width: size.width, height: size.height, child: child),
      ),
    ),
  );
}

void main() {
  testWidgets('PrepareEmptyHeroCard renders copy, actions, and highlights', (
    tester,
  ) async {
    var primaryTapped = false;
    var secondaryTapped = false;

    await tester.pumpWidget(
      _wrap(
        PrepareEmptyHeroCard(
          tone: PrepareHeroTone.cyan,
          eyebrowIcon: Icons.query_stats_outlined,
          eyebrowLabel: 'LOCAL ANALYTICS',
          title: 'No games to analyze yet',
          subtitle:
              'ChessEver is connected and ready. Download games to compute stats locally.',
          primaryActionLabel: 'Download 1,074 games',
          primaryActionIcon: Icons.download_rounded,
          onPrimaryAction: () => primaryTapped = true,
          secondaryActionLabel: 'Go to Accounts',
          secondaryActionIcon: Icons.arrow_forward_rounded,
          onSecondaryAction: () => secondaryTapped = true,
          highlights: const [
            PrepareHeroHighlight(
              icon: Icons.auto_stories_outlined,
              title: 'Opening repertoire',
              subtitle: 'White & Black lines by ECO.',
            ),
            PrepareHeroHighlight(
              icon: Icons.show_chart_rounded,
              title: 'Ratings & form',
              subtitle: 'Rating trends and streaks.',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('LOCAL ANALYTICS'), findsOneWidget);
    expect(find.text('No games to analyze yet'), findsOneWidget);
    expect(find.text('Download 1,074 games'), findsOneWidget);
    expect(find.text('Go to Accounts'), findsOneWidget);
    expect(find.text('Opening repertoire'), findsOneWidget);
    expect(find.text('Ratings & form'), findsOneWidget);

    await tester.tap(find.text('Download 1,074 games'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(primaryTapped, isTrue);

    await tester.tap(find.text('Go to Accounts'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(secondaryTapped, isTrue);
  });

  testWidgets('PrepareEmptyHeroCard fits narrow panes without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const PrepareEmptyHeroCard(
          tone: PrepareHeroTone.violet,
          eyebrowIcon: Icons.table_chart_outlined,
          eyebrowLabel: 'GAME DATABASE',
          title: 'No games to browse yet',
          subtitle: 'Connect an account and download games to browse them.',
          primaryActionLabel: 'Go to Accounts',
          primaryActionIcon: Icons.arrow_forward_rounded,
          highlights: [
            PrepareHeroHighlight(
              icon: Icons.filter_list_rounded,
              title: 'Instant filtering',
              subtitle: 'Slice by opening, opponent, result, or color.',
            ),
          ],
        ),
        size: const Size(380, 520),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No games to browse yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
