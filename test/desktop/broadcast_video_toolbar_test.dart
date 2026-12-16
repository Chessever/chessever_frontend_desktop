import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:flutter/gestures.dart';
import 'package:chessever/desktop/widgets/broadcast_video_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

BroadcastVideoStream stream({
  required String id,
  required String label,
  String? countryCode,
}) {
  return BroadcastVideoStream(
    id: id,
    label: label,
    countryCode: countryCode,
    provider: BroadcastVideoProvider.youtube,
    sourceId: id,
    url: 'https://example.com/$id',
  );
}

void main() {
  testWidgets('tapping the selected flag again toggles the video', (
    tester,
  ) async {
    var toggles = 0;
    final selections = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 420,
              child: BroadcastVideoToolbar(
                streams: <BroadcastVideoStream>[
                  stream(
                    id: 'en1',
                    label: 'Board · English',
                    countryCode: 'GB',
                  ),
                  stream(
                    id: 'es1',
                    label: 'Canal · Spanish',
                    countryCode: 'ES',
                  ),
                ],
                selectedId: 'en1',
                visible: true,
                pins: const <String>[],
                onSelect: (picked) => selections.add(picked.id),
                onToggle: () => toggles++,
                onPin: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final flags = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'desktop-broadcast-video-language-',
          ),
    );
    expect(flags, findsNWidgets(2));
    expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);
    expect(find.byIcon(Icons.open_in_new_rounded), findsNothing);
    expect(
      find.byKey(const ValueKey('desktop-broadcast-video-next')),
      findsNothing,
    );

    await tester.tap(flags.at(0));
    await tester.pump();
    expect(toggles, 1, reason: 'the highlighted flag closes its video');
    expect(selections, isEmpty);

    await tester.tap(flags.at(1));
    await tester.pump();
    expect(toggles, 1);
    expect(selections, <String>['es1'], reason: 'other flags still switch');
    // Let the hover tooltip's delay timer run out before teardown.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
    'top-docked stream menu opens below the flags and reports to the player',
    (tester) async {
      final menuStates = <bool>[];
      final selections = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 180,
                child: BroadcastVideoToolbar(
                  streams: <BroadcastVideoStream>[
                    stream(
                      id: 'en1',
                      label: 'Board · English',
                      countryCode: 'GB',
                    ),
                    stream(
                      id: 'en2',
                      label: 'Studio · English',
                      countryCode: 'GB',
                    ),
                    stream(
                      id: 'es1',
                      label: 'Canal · Spanish',
                      countryCode: 'ES',
                    ),
                  ],
                  selectedId: 'en1',
                  visible: true,
                  pins: const <String>[],
                  onSelect: (picked) => selections.add(picked.id),
                  onToggle: () {},
                  onPin: (_) {},
                  onMenuVisibilityChanged: menuStates.add,
                  openMenusBelow: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // The badge opens the English menu. The report must arrive before the
      // entrance animation ends: the web player stops taking clicks at once.
      await tester.tap(find.text('2'));
      await tester.pump();
      expect(menuStates, <bool>[true]);

      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.getRect(find.text('Studio')).top,
        greaterThan(tester.getRect(find.byType(BroadcastVideoToolbar)).bottom),
      );
      await tester.tap(find.text('Studio'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(selections, <String>['en2']);
      expect(menuStates.last, isFalse);

      // Let the hover tooltip's delay timer run out before teardown.
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('right-clicking a grouped channel pins that exact stream', (
    tester,
  ) async {
    final menuStates = <bool>[];
    final pins = <String>[];
    final selections = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 180,
              child: BroadcastVideoToolbar(
                streams: <BroadcastVideoStream>[
                  stream(
                    id: 'en1',
                    label: 'Board · English',
                    countryCode: 'GB',
                  ),
                  stream(
                    id: 'en2',
                    label: 'Studio · English',
                    countryCode: 'GB',
                  ),
                  stream(
                    id: 'es1',
                    label: 'Canal · Spanish',
                    countryCode: 'ES',
                  ),
                ],
                selectedId: 'en1',
                visible: true,
                pins: const <String>[],
                onSelect: (picked) => selections.add(picked.id),
                onToggle: () {},
                onPin: pins.add,
                onMenuVisibilityChanged: menuStates.add,
                openMenusBelow: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // The badge opens the English menu. The report must arrive before the
    // entrance animation ends: the web player stops taking clicks at once.
    await tester.tap(find.text('2'));
    await tester.pump();
    expect(menuStates, <bool>[true]);

    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.getRect(find.text('Studio')).top,
      greaterThan(tester.getRect(find.byType(BroadcastVideoToolbar)).bottom),
    );
    await tester.tap(
      find.text('Studio'),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(pins, isEmpty);
    expect(find.text('English · 2').hitTestable(), findsOneWidget);
    expect(find.text('Studio').hitTestable(), findsOneWidget);
    expect(menuStates, [true]);
    await tester.tap(find.text('Pin'));
    await tester.pumpAndSettle();
    expect(pins, ['en2']);
    expect(selections, isEmpty);
    expect(menuStates.last, isFalse);

    // Let the hover tooltip's delay timer run out before teardown.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('pinning from the list moves only that channel to its own flag', (
    tester,
  ) async {
    final pins = <String>[];
    final streams = [
      stream(id: 'en1', label: 'Board · English', countryCode: 'GB'),
      stream(id: 'en2', label: 'Studio · English', countryCode: 'GB'),
      stream(id: 'en3', label: 'Guest · English', countryCode: 'GB'),
      stream(id: 'es1', label: 'Canal · Spanish', countryCode: 'ES'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 230,
              child: StatefulBuilder(
                builder:
                    (context, setState) => BroadcastVideoToolbar(
                      streams: streams,
                      selectedId: 'en1',
                      visible: true,
                      pins: List.of(pins),
                      onSelect: (_) => fail('Pinning must not switch video'),
                      onToggle: () => fail('Pinning must not hide video'),
                      onPin: (id) => setState(() => pins.insert(0, id)),
                      openMenusBelow: true,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('3'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is DesktopTooltip && widget.message == 'Pin Studio',
      ),
    );
    await tester.pumpAndSettle();
    expect(pins, ['en2']);
    expect(find.text('English · 3'), findsNothing);
    final pinFlag = find.byKey(
      const ValueKey('desktop-broadcast-video-language-stream:en2'),
    );
    expect(pinFlag.hitTestable(), findsOneWidget);
    expect(
      tester.getCenter(pinFlag).dx,
      lessThan(tester.getCenter(find.text('2')).dx),
    );
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(find.text('English · 2'), findsOneWidget);
    expect(find.text('Studio'), findsNothing);
    expect(find.text('Board'), findsOneWidget);
    expect(find.text('Guest'), findsOneWidget);
  });

  testWidgets('overflow arrows reach and select the last pinned stream', (
    tester,
  ) async {
    final channels = [
      for (final code in [
        'GB',
        'TR',
        'ES',
        'RU',
        'IN',
        'FR',
        'BR',
        'PL',
        'DE',
        'IT',
      ])
        stream(id: code, label: 'Stream $code', countryCode: code),
    ];
    final selections = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: BroadcastVideoToolbar(
                streams: channels,
                selectedId: 'GB',
                visible: true,
                pins: channels.map((channel) => channel.id).toList(),
                onSelect: (channel) => selections.add(channel.id),
                onToggle: () {},
                onPin: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);
    final next = find.byKey(const ValueKey('desktop-broadcast-video-next'));
    final previous = find.byKey(
      const ValueKey('desktop-broadcast-video-previous'),
    );
    final first = find.byKey(
      const ValueKey('desktop-broadcast-video-language-stream:GB'),
    );
    final last = find.byKey(
      const ValueKey('desktop-broadcast-video-language-stream:IT'),
    );
    expect(first.hitTestable(), findsOneWidget);
    expect(last.hitTestable(), findsNothing);
    expect(next.hitTestable(), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    await tester.tap(last);
    expect(selections, ['IT']);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(first.hitTestable(), findsOneWidget);
  });

  testWidgets(
    'right-click offers Pin and reveals the new pin at the far left',
    (tester) async {
      final channels = [
        for (final code in [
          'GB',
          'TR',
          'ES',
          'RU',
          'IN',
          'FR',
          'BR',
          'PL',
          'DE',
          'IT',
        ])
          stream(id: code, label: 'Stream $code', countryCode: code),
      ];
      var pins = ['GB'];
      final calls = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder:
                  (context, setState) => Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 400,
                      child: BroadcastVideoToolbar(
                        streams: channels,
                        pins: pins,
                        selectedId: 'GB',
                        visible: true,
                        onSelect:
                            (_) => fail('Pinning must not select the stream'),
                        onToggle: () {},
                        onPin:
                            (id) => setState(() {
                              calls.add(id);
                              pins =
                                  pins.contains(id)
                                      ? pins.where((p) => p != id).toList()
                                      : [id, ...pins];
                            }),
                      ),
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.pump();
      final next = find.byKey(const ValueKey('desktop-broadcast-video-next'));
      final gb = find.byKey(
        const ValueKey('desktop-broadcast-video-language-stream:GB'),
      );
      final it = find.byKey(
        const ValueKey('desktop-broadcast-video-language-stream:IT'),
      );
      for (var i = 0; i < 2 && it.hitTestable().evaluate().isEmpty; i++) {
        await tester.tap(next);
        await tester.pumpAndSettle();
      }
      expect(it.hitTestable(), findsOneWidget);
      await tester.tap(
        it,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      await tester.tap(find.text('Pin'));
      await tester.pumpAndSettle();
      expect(calls, ['IT']);
      expect(it.hitTestable(), findsOneWidget);
      expect(tester.getCenter(it).dx, lessThan(tester.getCenter(gb).dx));
      await tester.tap(
        it,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unpin'));
      await tester.pumpAndSettle();
      expect(calls, ['IT', 'IT']);
      expect(gb.hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'plus circle sits at the leftmost corner of the stream circles row and local streams lead beside it',
    (tester) async {
      var addClicks = 0;
      final removed = <String>[];
      final local = BroadcastVideoStream(
        id: 'local-dQw4w9WgXcQ',
        label: 'My Coach',
        authorName: 'My Coach',
        provider: BroadcastVideoProvider.youtube,
        sourceId: 'dQw4w9WgXcQ',
        url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      final en = stream(id: 'en1', label: 'Board · English', countryCode: 'GB');
      final es = stream(id: 'es1', label: 'Canal · Spanish', countryCode: 'ES');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 420,
                child: BroadcastVideoToolbar(
                  streams: <BroadcastVideoStream>[local, en, es],
                  selectedId: local.id,
                  visible: true,
                  pins: const <String>[],
                  onSelect: (_) {},
                  onToggle: () {},
                  onPin: (_) {},
                  onAddVideo: () => addClicks++,
                  onRemoveLocalVideo: removed.add,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final toggle = find.byKey(
        const ValueKey('desktop-broadcast-video-toggle'),
      );
      final add = find.byKey(const ValueKey('desktop-broadcast-video-add'));
      final localFlag = find.byKey(
        const ValueKey('desktop-broadcast-video-language-stream:local-dQw4w9WgXcQ'),
      );
      final enFlag = find.byKey(
        const ValueKey('desktop-broadcast-video-language-stream:en1'),
      );

      expect(add, findsOneWidget);
      expect(
        find.descendant(of: add, matching: find.byIcon(Icons.add_rounded)),
        findsOneWidget,
      );
      // Camera toggle -> (+) circle -> local stream -> broadcast stream.
      expect(
        tester.getRect(toggle).right,
        lessThanOrEqualTo(tester.getRect(add).left),
      );
      expect(
        tester.getRect(add).right,
        lessThanOrEqualTo(tester.getRect(localFlag).left),
      );
      expect(
        tester.getRect(localFlag).right,
        lessThanOrEqualTo(tester.getRect(enFlag).left),
      );

      await tester.tap(add);
      await tester.pump();
      expect(addClicks, 1);

      // Right-clicking a local video offers Remove; broadcast streams do not.
      await tester.tap(
        enFlag,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('Remove'), findsNothing);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      await tester.tap(
        localFlag,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('Remove'), findsOneWidget);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(removed, ['local-dQw4w9WgXcQ']);

      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('empty stream row with onAddVideo shows only the plus circle', (
    tester,
  ) async {
    var addClicks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: BroadcastVideoToolbar(
              streams: const <BroadcastVideoStream>[],
              selectedId: '',
              visible: false,
              pins: const <String>[],
              onSelect: (_) {},
              onToggle: () {},
              onPin: (_) {},
              onAddVideo: () => addClicks++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey('desktop-broadcast-video-toggle')),
      findsNothing,
    );
    final add = find.byKey(const ValueKey('desktop-broadcast-video-add'));
    expect(add, findsOneWidget);
    await tester.tap(add);
    await tester.pump();
    expect(addClicks, 1);
    await tester.pump(const Duration(seconds: 5));
  });
}
