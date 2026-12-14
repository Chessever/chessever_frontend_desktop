import 'dart:async';

import 'package:chessever/desktop/widgets/phone_standing_row.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _player = PlayerStandingModel(
  name: 'Alexandria Verylongplayername Secondlastname',
  countryCode: 'NOR',
  title: 'WGM',
  fideId: 12345,
  score: 2618,
  scoreChange: 12,
  matchScore: '7.5 / 9',
  startNumber: 83,
  club: 'North Chess Club',
);

void main() {
  testWidgets(
    'phone row shows rank, player and points even on a narrow phone',
    (tester) async {
      for (final size in [320, 390, 430, 740]) {
        await _pump(tester, width: size.toDouble(), scale: size == 320 ? 2 : 1);
        expect(tester.takeException(), isNull);
        expect(find.text('1024'), findsOneWidget);
        expect(find.text('WGM'), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('WGM')).style!.fontSize,
          greaterThanOrEqualTo(9),
        );
        expect(find.text('2618'), findsOneWidget);
        expect(find.text('+12'), findsOneWidget);
        expect(find.byType(FederationFlag), findsOneWidget);
        expect(find.text('83'), findsNothing);
        expect(find.text(_player.club!), findsNothing);
        final name = tester.getRect(find.text(_player.name));
        final score = tester.getRect(find.text('7½'));
        expect(score.left, greaterThan(name.right));
        expect(score.right, closeTo(size - (size < 360 ? 8 : 12), .1));
        expect(
          tester.getTopLeft(find.text('2618')).dy,
          greaterThan(name.bottom),
        );
      }
    },
  );

  testWidgets(
    'phone row does not confuse missing scores or ratings with zero',
    (tester) async {
      const unpaired = PlayerStandingModel(
        name: 'Eve Chan',
        countryCode: '?',
        score: 0,
        scoreChange: 0,
        matchScore: null,
      );
      await _pump(tester, player: unpaired);
      expect(find.text('EC'), findsOneWidget);
      expect(find.byType(FederationFlag), findsNothing);
      expect(find.text('0'), findsNothing);
      expect(find.text('–'), findsOneWidget);
      for (final (source, expected) in [
        ('0.0 / 1', '0'),
        ('0.5/1', '½'),
        ('6.0/7', '6'),
        ('15.25 / 8', '15.25'),
        ('2½', '2½'),
      ]) {
        await _pump(tester, player: unpaired.copyWith(matchScore: source));
        expect(find.text(expected), findsOneWidget);
      }
    },
  );

  testWidgets('phone scorecard opens on tap and leaves swipes to the event', (
    tester,
  ) async {
    var opened = 0;
    var swipes = 0;
    await _pump(tester, onTap: () => opened++, onSwipe: () => swipes++);
    expect(
      find.bySemanticsLabel(RegExp('Rank 1024.*${_player.name}.*7½ points')),
      findsOneWidget,
    );
    await tester.drag(find.byType(PhoneStandingRow), const Offset(-155, 0));
    await tester.pumpAndSettle();
    expect(swipes, 1);
    expect(opened, 0);
    await tester.tap(find.text('7½'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(opened, 1);
  });

  testWidgets('phone standings keep initials while a single photo is pending', (
    tester,
  ) async {
    final photo = Completer<String?>();
    final requests = <String?>[];
    Future<String?> resolve(String? id) {
      requests.add(id);
      return photo.future;
    }

    await _pump(tester, resolver: resolve);
    expect(find.text('AS'), findsOneWidget);
    await _pump(
      tester,
      player: _player.copyWith(scoreChange: -3, matchScore: '8.0/10'),
      resolver: resolve,
    );
    expect(requests, ['12345']);
    expect(find.text('-3'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    photo.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('AS'), findsOneWidget);
    expect(find.byType(PlayerInitialsAvatar), findsOneWidget);
  });
}

Future<String?> _noPhoto(String? _) async => null;

Future<void> _pump(
  WidgetTester tester, {
  PlayerStandingModel player = _player,
  double width = 390,
  double scale = 1,
  VoidCallback? onTap,
  VoidCallback? onSwipe,
  Future<String?> Function(String?) resolver = _noPhoto,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 500);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF141416),
      builder: (context, _) {
        return Align(
          alignment: Alignment.topLeft,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: GestureDetector(
              onHorizontalDragEnd: (_) => onSwipe?.call(),
              child: PhoneStandingRow(
                player: player,
                rank: 1024,
                photoResolver: resolver,
                onOpenScoreCard: onTap ?? () {},
              ),
            ),
          ),
        );
      },
    ),
  );
  await tester.pump();
}
