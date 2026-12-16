import 'dart:io';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';

const _sections = ['Featured', 'Browse', 'Mine'];

class _Host extends StatefulWidget {
  const _Host({this.tabs = _sections, this.controls = true});

  final List<String> tabs;
  final bool controls;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int selected = 0;
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Widget _page(BuildContext context, int index) => ListView.builder(
    key: ValueKey('discovery-list-$index'),
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
    itemCount: 30,
    itemBuilder:
        (context, i) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            height: 72,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: AlignmentDirectional.centerStart,
            decoration: BoxDecoration(
              color: kBlack2Color,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: kDividerColor),
            ),
            child: Text(
              '${widget.tabs.isEmpty ? 'Item' : widget.tabs[index]} ${i + 1}',
              style: const TextStyle(color: kWhiteColor, fontSize: 15),
            ),
          ),
        ),
  );

  @override
  Widget build(BuildContext context) => PhoneDiscoveryPage(
    title: 'Collections',
    icon: Icons.auto_stories_rounded,
    trailing: PhoneEventButton(
      label: 'Show board grid',
      icon: const Icon(FIcons.layoutGrid),
      onPress: () {},
    ),
    tabs: widget.tabs,
    selected: selected,
    onSelected: (index) => setState(() => selected = index),
    controls:
        widget.controls
            ? Padding(
              key: const ValueKey('discovery-controls'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final label in ['All', 'Classical', 'Rapid', 'Blitz'])
                    Chip(label: Text(label)),
                ],
              ),
            )
            : null,
    searchController: search,
    onSearch: (_) {},
    pageBuilder: _page,
  );
}

Future<void> _pump(
  WidgetTester tester,
  Size size, {
  List<String> tabs = _sections,
  bool controls = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: RepaintBoundary(
        key: phoneShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.dark(),
          home: Scaffold(
            backgroundColor: kBlackColor,
            body: FTheme(
              data: FThemes.zinc.dark,
              child: CompactWebLayout(
                enabled: true,
                child: PhoneWebActions(
                  onSearch: () {},
                  onBack: () {},
                  onBotvinnik: () {},
                  onProfile: ({onTodayOptions}) {},
                  onPane: (_) {},
                  child: _Host(tabs: tabs, controls: controls),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _scrollList(WidgetTester tester, double by) async {
  final list = find.byWidgetPredicate(
    (w) => w is ListView && '${w.key}'.contains('discovery-list'),
  );
  await tester.drag(list.first, Offset(0, -by));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

CollapsingHeaderPhase _phase(WidgetTester tester) =>
    CollapsingHeaderController.maybeOf(
      tester.element(find.byKey(const ValueKey('discovery-content'))),
    )!.phase;

Finder get _bar => find.byKey(const ValueKey('discovery-folded-bar'));

void main() {
  final shots = Platform.environment['WAVE2_SHOTS_DIR'];

  // Phone portrait, a small phone, a phone in landscape, a mid width, and
  // the tablet and desktop widths the grid contract names.
  for (final size in const [
    Size(375, 812),
    Size(320, 568),
    Size(740, 360),
    Size(560, 900),
    Size(768, 1024),
    Size(1280, 800),
  ]) {
    testWidgets('the discovery page sits on the page grid at $size', (
      tester,
    ) async {
      await _pump(tester, size);
      final page = find.byType(PhoneDiscoveryPage);
      final background = tester.widget<ColoredBox>(
        find.descendant(of: page, matching: find.byType(ColoredBox)).first,
      );
      expect(background.color, kBackgroundColor);
      // The section strip spans the phone gutter on both sides.
      final strip = tester.getRect(find.byType(PhoneEventStrip));
      expect(strip.left, PageGrid.compactGutter);
      expect(strip.right, size.width - PageGrid.compactGutter);
      // The title row's Back icon lines up with that edge (its 44 px hit
      // box is centred on the icon).
      final back = tester.getRect(
        find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is PhoneEventButton && w.label == 'Back',
          ),
          matching: find.byType(Icon),
        ),
      );
      expect(back.left, closeTo(PageGrid.compactGutter, 2));
      expect(tester.takeException(), isNull);

      await _scrollList(tester, 300);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the header folds to Back and the section strip', (tester) async {
    await _pump(tester, const Size(375, 812));
    expect(_phase(tester), CollapsingHeaderPhase.expanded);
    expect(_bar, findsNothing);

    await _scrollList(tester, 300);
    expect(_phase(tester), CollapsingHeaderPhase.collapsed);
    // The bar keeps Back and the sections; the title row and the filters
    // are folded away.
    expect(_bar.hitTestable(), findsOneWidget);
    expect(
      find.descendant(of: _bar, matching: find.byType(PhoneEventStrip)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _bar,
        matching: find.byWidgetPredicate(
          (w) => w is PhoneEventButton && w.label == 'Back',
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Classical').hitTestable(), findsNothing);
    expect(tester.getRect(_bar).top, 0);
    expect(tester.getRect(_bar).height, 56);
    // The floating search stays on the list (it hides while scrolling
    // down, as before, and comes back on the way up).
    expect(find.byKey(const ValueKey('event-search')), findsOneWidget);

    // Reveal drops the full header over the list.
    await tester.tap(find.byKey(const ValueKey('discovery-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_phase(tester), CollapsingHeaderPhase.peeking);
    expect(find.text('Classical').hitTestable(), findsOneWidget);
    await _scrollList(tester, 40);
    expect(_phase(tester), CollapsingHeaderPhase.collapsed);

    // A section picked in the bar opens with its header.
    await tester.tap(find.descendant(of: _bar, matching: find.text('Browse')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.state<_HostState>(find.byType(_Host)).selected, 1);
    expect(_phase(tester), CollapsingHeaderPhase.expanded);
    expect(find.text('Browse 1'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a swipe still changes the section', (tester) async {
    await _pump(tester, const Size(375, 812));
    await tester.dragFrom(const Offset(300, 500), const Offset(-220, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.state<_HostState>(find.byType(_Host)).selected, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an open search keeps its field and never folds', (tester) async {
    await _pump(tester, const Size(375, 812));
    await tester.tap(find.byKey(const ValueKey('event-search')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(DesktopSearchField), findsOneWidget);
    await _scrollList(tester, 300);
    expect(_phase(tester), CollapsingHeaderPhase.expanded);
    expect(find.byType(DesktopSearchField).hitTestable(), findsOneWidget);
  });

  testWidgets('a page without sections keeps its title row', (tester) async {
    await _pump(tester, const Size(375, 812), tabs: const []);
    await _scrollList(tester, 300);
    expect(_phase(tester), CollapsingHeaderPhase.collapsed);
    expect(
      find.descendant(of: _bar, matching: find.text('Collections')),
      findsOneWidget,
    );
    expect(tester.getRect(_bar).height, 56);
    expect(find.text('Classical').hitTestable(), findsNothing);
    // The folded title row keeps a way back to the folded controls.
    await tester.tap(find.byKey(const ValueKey('discovery-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_phase(tester), CollapsingHeaderPhase.peeking);
    expect(find.text('Classical').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page with nothing to fold stays put', (tester) async {
    await _pump(tester, const Size(375, 812), tabs: const [], controls: false);
    await _scrollList(tester, 300);
    expect(_phase(tester), CollapsingHeaderPhase.expanded);
    expect(_bar, findsNothing);
  });

  group('shots', () {
    setUpAll(loadPhoneFonts);
    for (final (name, size) in [
      ('375', const Size(375, 812)),
      ('landscape-740', const Size(740, 360)),
      ('768', const Size(768, 1024)),
      ('1280', const Size(1280, 800)),
    ]) {
      testWidgets('discovery page $name', (tester) async {
        await _pump(tester, size);
        await capturePhoneShot(tester, shots!, 'discovery-$name');
        await _scrollList(tester, 400);
        await capturePhoneShot(tester, shots, 'discovery-$name-scrolled');
      });
    }
    testWidgets('discovery page without tabs', (tester) async {
      await _pump(
        tester,
        const Size(375, 812),
        tabs: const [],
        controls: false,
      );
      await capturePhoneShot(tester, shots!, 'discovery-plain');
      await _scrollList(tester, 400);
      await capturePhoneShot(tester, shots, 'discovery-plain-scrolled');
    });
  }, skip: shots == null ? 'Set WAVE2_SHOTS_DIR to capture shots' : null);
}
