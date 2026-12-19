import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/services/desktop_window.dart';
import 'package:chessever/desktop/services/web_picture_in_picture.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/appearance.dart';
import 'package:chessever/desktop/state/board_picture_in_picture_mode.dart';
import 'package:chessever/desktop/web_picture_in_picture_host.dart';
import 'package:chessever/web/browser_picture_in_picture_window.dart';

class _FakeWindow implements BrowserPictureInPictureWindow {
  _FakeWindow(this.viewId, this._onClosed);

  @override
  final int viewId;

  final void Function()? _onClosed;
  final List<String> titles = <String>[];
  final List<bool> lightModes = [];
  int focusOpenerCalls = 0;
  bool _open = true;

  @override
  bool get isOpen => _open;

  @override
  Future<void> get closed async {}

  @override
  void setTitle(String title) => titles.add(title);

  @override
  void setLightMode(bool light) => lightModes.add(light);

  @override
  void focusOpener() => focusOpenerCalls++;

  /// The window's own close button, or [close].
  void closeByUser() {
    if (!_open) return;
    _open = false;
    _onClosed?.call();
  }

  @override
  Future<void> close() async => closeByUser();
}

class _Harness {
  _Harness() {
    controller = WebPictureInPicture(
      isSupported: () => true,
      openWindow: ({
        required double width,
        required double height,
        required String title,
        void Function()? onClosed,
      }) async {
        requestedSizes.add(Size(width, height));
        final window = _FakeWindow(100 + windows.length, onClosed);
        windows.add(window);
        return window;
      },
    );
    mainContainer = ProviderContainer();
    controller.configure(
      mainContainer: mainContainer,
      createContainer: () {
        final container = ProviderContainer();
        pipContainers.add(container);
        return container;
      },
      onHidden: () => hiddenCalls++,
      onGameChanged: changedGames.add,
    );
  }

  late final WebPictureInPicture controller;
  late final ProviderContainer mainContainer;
  final List<_FakeWindow> windows = <_FakeWindow>[];
  final List<Size> requestedSizes = <Size>[];
  final List<ProviderContainer> pipContainers = <ProviderContainer>[];
  final List<String> changedGames = <String>[];
  int hiddenCalls = 0;
}

BoardTabGameArgs _args(String gameId, {String label = 'Carlsen vs Nakamura'}) {
  return BoardTabGameArgs(
    gameId: gameId,
    pgn: '1. e4 e5 *',
    label: label,
    whiteName: 'Carlsen',
    blackName: 'Nakamura',
  );
}

DesktopBoardWindowPayload _pipPayload(String gameId, {String? label}) {
  return DesktopBoardWindowPayload.fromArgs(
    _args(gameId, label: label ?? 'Carlsen vs Nakamura'),
    pictureInPicture: true,
  );
}

void main() {
  test('is offered only in a configured browser that supports it', () {
    final unconfigured = WebPictureInPicture(isSupported: () => true);
    expect(unconfigured.isAvailable, isFalse);

    final unsupported = WebPictureInPicture(isSupported: () => false)
      ..configure(
        mainContainer: ProviderContainer(),
        createContainer: ProviderContainer.new,
      );
    expect(unsupported.isAvailable, isFalse);

    expect(_Harness().controller.isAvailable, isTrue);
  });

  test('opens one window with a PiP board in its own container', () async {
    final h = _Harness();
    addTearDown(h.mainContainer.dispose);

    await h.controller.showOrReplace(_pipPayload('live-1'));

    expect(h.windows, hasLength(1));
    expect(h.requestedSizes.single, DesktopWindow.pictureInPictureDefaultSize);
    final session = h.controller.session.value!;
    expect(session.window.viewId, 100);
    expect(identical(session.container, h.mainContainer), isFalse);
    expect(session.container.read(boardPictureInPictureModeProvider), isTrue);
    // The page's own board never switches to PiP mode.
    expect(h.mainContainer.read(boardPictureInPictureModeProvider), isFalse);
    expect(
      session.container
          .read(boardTabGameArgsByTabIdProvider)[session.tabId]
          ?.gameId,
      'live-1',
    );
    expect(h.controller.isOpen, isTrue);
    session.container.dispose();
  });

  testWidgets('PiP follows appearance without replacing the open board', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    dispatcher.platformBrightnessTestValue = Brightness.light;
    final h = _Harness();
    addTearDown(h.mainContainer.dispose);
    final mode = h.mainContainer.read(themeModeProvider.notifier);
    mode.mirror(ThemeMode.system);
    await h.controller.showOrReplace(_pipPayload('live-1'));
    final session = h.controller.session.value!;
    addTearDown(session.container.dispose);
    expect(session.container.read(themeModeProvider), ThemeMode.system);
    final window = h.windows.single;
    expect(window.lightModes, [true]);
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pump(Duration.zero);
    expect(window.lightModes, [true, false]);
    mode.mirror(ThemeMode.light);
    await tester.pump(Duration.zero);
    expect(window.lightModes.last, isTrue);
    mode.mirror(ThemeMode.dark);
    await tester.pump(Duration.zero);
    expect(window.lightModes.last, isFalse);
    expect(session.container.read(themeModeProvider), ThemeMode.dark);
    expect(h.controller.session.value, same(session));
    expect(
      session.container
          .read(boardTabGameArgsByTabIdProvider)[session.tabId]
          ?.gameId,
      'live-1',
    );
  });

  test('a second game replaces the open window board in place', () async {
    final h = _Harness();
    addTearDown(h.mainContainer.dispose);

    await h.controller.showOrReplace(_pipPayload('live-1'));
    final first = h.controller.session.value!;
    await h.controller.showOrReplace(
      _pipPayload('live-2', label: 'Gukesh vs Ding'),
    );

    expect(h.windows, hasLength(1), reason: 'one PiP window at a time');
    final session = h.controller.session.value!;
    expect(identical(session, first), isTrue);
    expect(
      session.container
          .read(boardTabGameArgsByTabIdProvider)[session.tabId]
          ?.gameId,
      'live-2',
    );
    expect(h.windows.single.titles, ['Gukesh vs Ding']);
    session.container.dispose();
  });

  testWidgets('closing the window clears the session and tells the page', (
    tester,
  ) async {
    final h = _Harness();
    addTearDown(h.mainContainer.dispose);

    await h.controller.showOrReplace(_pipPayload('live-1'));
    final pipContainer = h.pipContainers.single;
    h.windows.single.closeByUser();

    expect(h.controller.session.value, isNull);
    expect(h.controller.isOpen, isFalse);
    expect(h.hiddenCalls, 1);

    // Disposed only after the frame that unmounts the PiP widgets.
    await tester.pump();
    expect(
      () => pipContainer.read(boardPictureInPictureModeProvider),
      throwsA(anything),
    );

    // The next request opens a fresh window.
    await h.controller.showOrReplace(_pipPayload('live-3'));
    expect(h.windows, hasLength(2));
    h.controller.session.value!.container.dispose();
  });

  testWidgets('close() closes the window through the same path', (
    tester,
  ) async {
    final h = _Harness();
    addTearDown(h.mainContainer.dispose);
    await h.controller.showOrReplace(_pipPayload('live-1'));

    await h.controller.close();
    await tester.pump();

    expect(h.windows.single.isOpen, isFalse);
    expect(h.controller.session.value, isNull);
    expect(h.hiddenCalls, 1);
  });

  test('reports game changes only while a window is open', () async {
    final h = _Harness();
    addTearDown(h.mainContainer.dispose);

    h.controller.reportGameChanged('live-9');
    expect(h.changedGames, isEmpty);

    await h.controller.showOrReplace(_pipPayload('live-1'));
    h.controller.reportGameChanged('  live-2 ');
    h.controller.reportGameChanged('   ');
    expect(h.changedGames, ['live-2']);
    h.controller.session.value!.container.dispose();
  });

  test('return to the tab opens the PiP game in the page', () async {
    final h = _Harness();
    addTearDown(h.mainContainer.dispose);
    await h.controller.showOrReplace(_pipPayload('live-1'));

    final restored = h.controller.restoreToMainWindow(
      DesktopBoardWindowPayload.fromArgs(_args('live-1')).encode(),
    );

    expect(restored, isTrue);
    final byTab = h.mainContainer.read(boardTabGameArgsByTabIdProvider);
    expect(byTab.values.map((args) => args.gameId), contains('live-1'));
    expect(h.windows.single.focusOpenerCalls, 1);
    h.controller.session.value!.container.dispose();
  });

  test('rejects a payload that is not a PiP board', () async {
    final h = _Harness();
    addTearDown(h.mainContainer.dispose);

    await expectLater(
      h.controller.showOrReplace(
        DesktopBoardWindowPayload.fromArgs(_args('live-1')),
      ),
      throwsFormatException,
    );
    expect(h.windows, isEmpty);
  });

  testWidgets('the host never remounts the page when PiP opens or closes', (
    tester,
  ) async {
    final h = _Harness();
    addTearDown(h.mainContainer.dispose);
    final pageKey = GlobalKey<_CounterState>();

    await tester.pumpWidget(
      WebPictureInPictureHost(
        controller: h.controller,
        child: _Counter(key: pageKey),
      ),
    );
    pageKey.currentState!.count = 7;
    final pageState = pageKey.currentState;

    await h.controller.showOrReplace(_pipPayload('live-1'));
    await tester.pump();
    expect(identical(pageKey.currentState, pageState), isTrue);

    h.windows.single.closeByUser();
    await tester.pump();
    expect(identical(pageKey.currentState, pageState), isTrue);
    expect(pageKey.currentState!.count, 7);
  });
}

class _Counter extends StatefulWidget {
  const _Counter({super.key});

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;

  @override
  Widget build(BuildContext context) =>
      Text('$count', textDirection: TextDirection.ltr);
}
