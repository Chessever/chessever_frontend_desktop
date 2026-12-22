import 'dart:async';

import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/widgets/broadcast_video_panel.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Streams extends BroadcastVideoStreamsNotifier {
  _Streams(this.answer);
  final Future<ResolvedBroadcastVideoStreams> answer;

  @override
  Future<ResolvedBroadcastVideoStreams> build(BroadcastVideoScope arg) =>
      answer;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(const {}));

  const scope = BroadcastVideoScope(tourId: 'tour', roundId: 'round');

  Future<Completer<ResolvedBroadcastVideoStreams>> open(
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 700);
    addTearDown(tester.view.reset);
    final answer = Completer<ResolvedBroadcastVideoStreams>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          broadcastVideoStreamsProvider.overrideWith(
            () => _Streams(answer.future),
          ),
        ],
        child: MaterialApp(
          home: FTheme(
            data: FThemes.zinc.dark,
            child: Scaffold(
              body: CollapsingHeaderLayout(
                collapsedBar: const SizedBox(height: 40),
                header: const Column(
                  children: [
                    SizedBox(height: 100),
                    EventVideoRow(
                      scope: scope,
                      platform: BroadcastVideoClientPlatform.web,
                      child: BroadcastVideoPanel(
                        tourId: 'tour',
                        roundId: 'round',
                        tournamentStorageId: 'event',
                        eventOverview: true,
                        clientPlatform: BroadcastVideoClientPlatform.web,
                      ),
                    ),
                  ],
                ),
                body: ListView(
                  children: [
                    for (var i = 0; i < 40; i++)
                      SizedBox(height: 60, child: Text('Game $i')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    return answer;
  }

  double games(WidgetTester tester) =>
      tester.getTopLeft(find.text('Game 0')).dy;

  testWidgets('a late video row does not move the games', (tester) async {
    final answer = await open(tester);
    final before = games(tester);
    answer.complete(
      ResolvedBroadcastVideoStreams.fromJson({
        'source': {'scope': 'round', 'id': 'round'},
        'streams': [
          {
            'id': 'en',
            'label': 'English commentary',
            'provider': 'kick',
            'sourceId': 'chess',
            'url': 'https://kick.com/chess',
            'language': 'en',
            'platforms': ['web'],
          },
        ],
      }),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-toggle')),
      findsOneWidget,
    );
    expect(games(tester), before);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without video the room goes only while the header is folded', (
    tester,
  ) async {
    final answer = await open(tester);
    final before = games(tester);
    answer.complete(ResolvedBroadcastVideoStreams.empty);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(games(tester), before);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(games(tester), before - EventVideoRow.height);
    await tester.pumpWidget(const SizedBox());
  });
}
