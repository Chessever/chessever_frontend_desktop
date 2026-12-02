import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:flutter/gestures.dart';
import 'package:chessever/desktop/widgets/broadcast_video_toolbar.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:country_flags/country_flags.dart';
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

  testWidgets('language marks are circular cover-cropped flags', (
    tester,
  ) async {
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
                    id: 'en2',
                    label: 'Studio · English',
                    countryCode: 'US',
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
                onSelect: (_) {},
                onToggle: () {},
                onPin: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(CountryFlag), findsNWidgets(3));
    expect(find.byType(ClipOval), findsNWidgets(3));
    final flags = tester.widgetList<CountryFlag>(find.byType(CountryFlag));
    for (final flag in flags) {
      final theme = flag.theme as ImageTheme;
      expect(theme.shape, isA<Rectangle>());
      expect(theme.width, 33);
      expect(theme.height, 22);
    }
  });

  testWidgets('grouped languages keep an overlapping count badge', (
    tester,
  ) async {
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
                    countryCode: 'US',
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
                onSelect: (_) {},
                onToggle: () {},
                onPin: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('2'), findsOneWidget);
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

  testWidgets('video camera leads the rail with no permanent pin button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              child: BroadcastVideoToolbar(
                streams: <BroadcastVideoStream>[
                  for (final entry in <(String, String, String)>[
                    ('en', 'Board · English', 'GB'),
                    ('za', 'Johannesburg · English', 'ZA'),
                    ('tr', 'Ankara · Turkish', 'TR'),
                    ('ph', 'Manila · English', 'PH'),
                    ('id', 'Jakarta · English', 'ID'),
                    ('ru', 'Moscow · Russian', 'RU'),
                    ('es', 'Madrid · Spanish', 'ES'),
                    ('in', 'Delhi · Hindi', 'IN'),
                    ('pl', 'Warsaw · Polish', 'PL'),
                    ('br', 'Rio · Portuguese', 'BR'),
                    ('fr', 'Paris · French', 'FR'),
                  ])
                    stream(
                      id: entry.$1,
                      label: entry.$2,
                      countryCode: entry.$3,
                    ),
                ],
                selectedId: 'en',
                visible: true,
                pins: const <String>[],
                onSelect: (_) {},
                onToggle: () {},
                onPin: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final scroll = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    );
    expect(scroll.clipBehavior, isNot(Clip.none));

    final toggle = tester.getRect(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-toggle')),
    );
    final rail = tester.getRect(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-languages')),
    );
    // Web #890: the camera is a 38px lead-in slot, not a trailing action, so
    // no scrollbar gutter or divider can push it off the flags' centre line.
    expect(toggle.right, lessThanOrEqualTo(rail.left));
    expect(toggle.width, BroadcastVideoToolbar.slot);
    expect(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-actions')),
      findsNothing,
    );
    expect(find.text('⋯'), findsNothing);
  });

  testWidgets('the selected flag keeps a single unboxed cyan ring', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 260,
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
                onSelect: (_) {},
                onToggle: () {},
                onPin: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final decorations =
        tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byKey(
                  const ValueKey<String>(
                    'desktop-broadcast-video-language-stream:en1',
                  ),
                ),
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .toList();
    final primaryRings =
        decorations
            .where(
              (decoration) =>
                  decoration.border != null &&
                  (decoration.border! as Border).top.color == kPrimaryColor,
            )
            .toList();
    expect(primaryRings, hasLength(1), reason: 'no second inset ring');
    final ring = primaryRings.single;
    expect(ring.shape, BoxShape.circle);
    expect(ring.color, isNull, reason: 'the ring is not filled');
    expect((ring.border! as Border).top.width, 1);
    expect(
      decorations.every((decoration) => decoration.color == null),
      isTrue,
      reason: 'the selected circle keeps no primary tint fill',
    );
  });

  testWidgets('grouped counts are plain numerals, not pills', (tester) async {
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
                    countryCode: 'US',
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
                onSelect: (_) {},
                onToggle: () {},
                onPin: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final badge = tester.widget<Container>(
      find.ancestor(of: find.text('2'), matching: find.byType(Container)).first,
    );
    expect(badge.decoration, isNull, reason: 'no pill fill or edge');
    expect(badge.foregroundDecoration, isNull);
    final numeral = tester.widget<Text>(find.text('2'));
    expect(numeral.style?.color, kPrimaryColor);
    expect(numeral.style?.fontWeight, FontWeight.w800);
  });
}
