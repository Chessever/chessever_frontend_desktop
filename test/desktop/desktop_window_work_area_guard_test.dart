import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
// Runs on screen_retriever's nativeapi-backed legacy bridge.
// ignore_for_file: deprecated_member_use
import 'package:screen_retriever/legacy.dart';

import 'package:chessever/desktop/services/desktop_window_work_area_guard.dart';

/// Trello #1247 QA scenarios, run against a simulated Windows desktop.
///
/// The fake reproduces what the Windows plugins and the OS do, in physical
/// pixels: screen_retriever reports each monitor's work area divided by that
/// monitor's own scale, window_manager reports the window rect divided by the
/// window's scale, WM_DPICHANGED keeps the window's top-left and rescales its
/// size, and a maximized window overhangs the work area by its frame but never
/// shrinks below the minimum size.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeWindowsDesktop desktop;
  late DesktopWindowWorkAreaGuard guard;

  void install(_FakeWindowsDesktop fake) {
    desktop = fake;
    guard = DesktopWindowWorkAreaGuard.forTesting(
      windowScale: () => desktop.windowScale,
      perMonitorScaling: true,
      getAllDisplays: desktop.getAllDisplays,
      getBounds: desktop.getBounds,
      setBounds: desktop.setBounds,
      setMinimumSize: desktop.setMinimumSize,
      isFullScreen: desktop.isFullScreen,
      isMinimized: desktop.isMinimized,
      isMaximized: desktop.isMaximized,
      maximize: desktop.maximize,
      unmaximize: desktop.unmaximize,
    );
  }

  /// Lets the guard's debounce timer fire and its platform calls finish.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 600));

  test('changing Windows scaling 100 % to 150 % refits the window', () async {
    final laptop = _Monitor('laptop', const Rect.fromLTWH(0, 0, 1920, 1032), 1);
    install(
      _FakeWindowsDesktop(
        monitors: [laptop],
        windowLogical: const Rect.fromLTWH(240, 66, 1440, 900),
        windowScale: 1,
      ),
    );
    await guard.debugCheck(environmentChanged: true);
    expect(desktop.calls, isNot(contains('setBounds')));

    // The user picks 150 %: the work area shrinks to 1280x688 logical while
    // WM_DPICHANGED keeps the window at 1440x900 logical.
    laptop.scale = 1.5;
    desktop.settleDpi();
    expect(desktop.fitsWorkArea(), isFalse);

    guard.didChangeMetrics();
    await settle();

    expect(desktop.calls, contains('setBounds'));
    expect(desktop.fitsWorkArea(), isTrue);
    expect(desktop.minimumLogical, const Size(1024, 640));
  });

  test('moving to a laptop with different scaling refits the window after '
      'the drag, never during it', () async {
    final monitor = _Monitor(
      'monitor',
      const Rect.fromLTWH(0, 0, 2560, 1400),
      1,
    );
    final laptop = _Monitor(
      'laptop',
      const Rect.fromLTWH(2560, 0, 1920, 1032),
      1.5,
    );
    install(
      _FakeWindowsDesktop(
        monitors: [monitor, laptop],
        windowLogical: const Rect.fromLTWH(200, 100, 1800, 1000),
        windowScale: 1,
      ),
    );
    await guard.debugCheck(environmentChanged: true);
    expect(desktop.fitsWorkArea(), isTrue);

    // Drag across: the window lands on the laptop mid-drag and Windows
    // gives it the laptop's DPI, making it 2700x1500 physical.
    desktop.windowPhysical = desktop.windowPhysical.translate(2560, 0);
    desktop.settleDpi();
    expect(desktop.windowScale, 1.5);
    expect(desktop.fitsWorkArea(), isFalse);
    desktop.calls.clear();
    for (var i = 0; i < 5; i++) {
      guard.onWindowMove();
      guard.didChangeMetrics();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    expect(desktop.calls, isNot(contains('setBounds')));

    guard.onWindowMoved();
    await settle();

    expect(desktop.calls, contains('setBounds'));
    expect(desktop.monitorOfWindow(), laptop);
    expect(desktop.fitsWorkArea(), isTrue);
  });

  test('a window maximized under a big-monitor minimum re-maximizes into '
      'the laptop work area', () async {
    final laptop = _Monitor(
      'laptop',
      const Rect.fromLTWH(0, 0, 1920, 1032),
      1.5,
    );
    final fake = _FakeWindowsDesktop(
      monitors: [laptop],
      windowLogical: const Rect.fromLTWH(24, 24, 1232, 640),
      windowScale: 1.5,
    );
    // Startup on the big monitor left the old 1024x720 minimum behind;
    // maximizing on the laptop then overshoots its 688 px work area.
    fake.minimumLogical = const Size(1024, 720);
    install(fake);
    await desktop.maximize();
    expect(desktop.fitsWorkArea(), isFalse);

    await guard.debugCheck(environmentChanged: true);

    expect(desktop.minimumLogical, const Size(1024, 640));
    expect(desktop.calls, containsAllInOrder(['unmaximize', 'maximize']));
    expect(desktop.maximized, isTrue);
    expect(desktop.fitsWorkArea(), isTrue);
  });

  test('a window on the 100 % monitor is not mistaken for the 150 % laptop '
      'whose logical rect overlaps it', () async {
    // EnumDisplayMonitors order is not guaranteed; the laptop comes first.
    // Its per-monitor logical rect (x 1707-2987) overlaps the monitor's
    // (x 0-2560), and the window's centre (x 1800) lies in both.
    final laptop = _Monitor(
      'laptop',
      const Rect.fromLTWH(2560, 0, 1920, 1032),
      1.5,
    );
    final monitor = _Monitor(
      'monitor',
      const Rect.fromLTWH(0, 0, 2560, 1400),
      1,
    );
    install(
      _FakeWindowsDesktop(
        monitors: [laptop, monitor],
        windowLogical: const Rect.fromLTWH(1100, 100, 1400, 900),
        windowScale: 1,
      ),
    );

    guard.onScreenEvent('display-added');
    await settle();

    expect(desktop.calls, isNot(contains('setBounds')));
    expect(desktop.windowPhysical, const Rect.fromLTWH(1100, 100, 1400, 900));
  });

  test('a manual resize on the same display is never fought', () async {
    final laptop = _Monitor('laptop', const Rect.fromLTWH(0, 0, 1366, 728), 1);
    install(
      _FakeWindowsDesktop(
        monitors: [laptop],
        windowLogical: const Rect.fromLTWH(24, 24, 1318, 680),
        windowScale: 1,
      ),
    );
    await guard.debugCheck(environmentChanged: true);

    // The user drags the bottom edge down under the taskbar.
    desktop.windowPhysical = const Rect.fromLTWH(24, 24, 1318, 744);
    desktop.calls.clear();
    guard.onWindowResize();
    guard.onWindowResized();
    await settle();

    expect(desktop.calls, isNot(contains('setBounds')));
    expect(desktop.windowPhysical, const Rect.fromLTWH(24, 24, 1318, 744));
  });

  test(
    'restore and maximize events on the same display change nothing',
    () async {
      final laptop = _Monitor(
        'laptop',
        const Rect.fromLTWH(0, 0, 1920, 1032),
        1.25,
      );
      install(
        _FakeWindowsDesktop(
          monitors: [laptop],
          windowLogical: const Rect.fromLTWH(24, 24, 1440, 760),
          windowScale: 1.25,
        ),
      );
      await guard.debugCheck(environmentChanged: true);
      desktop.calls.clear();

      await desktop.maximize();
      guard.onWindowMaximize();
      await settle();
      await desktop.unmaximize();
      guard.onWindowUnmaximize();
      await settle();

      expect(
        desktop.calls.where(
          (call) => call == 'setBounds' || call == 'setMinimumSize',
        ),
        isEmpty,
      );
      expect(desktop.fitsWorkArea(), isTrue);
    },
  );

  test(
    'unplugging the monitor the window was on refits it to the laptop',
    () async {
      final laptop = _Monitor(
        'laptop',
        const Rect.fromLTWH(0, 0, 1920, 1032),
        1.25,
      );
      final monitor = _Monitor(
        'monitor',
        const Rect.fromLTWH(1920, 0, 2560, 1400),
        1,
      );
      install(
        _FakeWindowsDesktop(
          monitors: [laptop, monitor],
          windowLogical: const Rect.fromLTWH(2000, 40, 2200, 1300),
          windowScale: 1,
        ),
      );
      await guard.debugCheck(environmentChanged: true);
      expect(desktop.fitsWorkArea(), isTrue);

      // Windows moves the orphaned window onto the laptop and applies its DPI.
      desktop.monitors.remove(monitor);
      desktop.windowPhysical = Rect.fromLTWH(
        100,
        40,
        desktop.windowPhysical.width,
        desktop.windowPhysical.height,
      );
      desktop.settleDpi();
      expect(desktop.fitsWorkArea(), isFalse);

      guard.onScreenEvent('display-removed');
      await settle();

      expect(desktop.fitsWorkArea(), isTrue);
      expect(desktop.minimumLogical, const Size(1024, 720));
    },
  );
}

class _Monitor {
  _Monitor(this.id, this.workPhysical, this.scale);

  final String id;

  /// rcWork: the monitor minus its taskbar, in physical pixels.
  final Rect workPhysical;
  double scale;
}

class _FakeWindowsDesktop {
  _FakeWindowsDesktop({
    required this.monitors,
    required Rect windowLogical,
    required this.windowScale,
  }) : windowPhysical = _scale(windowLogical, windowScale);

  final List<_Monitor> monitors;
  Rect windowPhysical;
  double windowScale;
  bool maximized = false;
  Rect? _restoreRect;
  Size minimumLogical = const Size(1024, 720);
  final List<String> calls = [];

  /// Windows sizes the maximized frame past each work-area edge by this many
  /// logical pixels.
  static const double _maximizedOverhang = 8;

  _Monitor monitorOfWindow() => monitors.firstWhere(
    (monitor) => monitor.workPhysical.contains(windowPhysical.center),
    orElse: () => monitors.first,
  );

  /// Whether the window sits inside its monitor's work area, allowing the
  /// maximized frame overhang Windows always adds.
  bool fitsWorkArea() {
    final monitor = monitorOfWindow();
    final slack = (_maximizedOverhang + 1) * monitor.scale;
    final work = monitor.workPhysical.inflate(slack);
    return work.contains(windowPhysical.topLeft) &&
        windowPhysical.right <= work.right &&
        windowPhysical.bottom <= work.bottom;
  }

  /// WM_DPICHANGED: keep the top-left, rescale by the DPI ratio.
  void settleDpi() {
    final scale = monitorOfWindow().scale;
    if (scale == windowScale) return;
    final ratio = scale / windowScale;
    windowPhysical = Rect.fromLTWH(
      windowPhysical.left,
      windowPhysical.top,
      windowPhysical.width * ratio,
      windowPhysical.height * ratio,
    );
    windowScale = scale;
  }

  void _maximize() {
    final monitor = monitorOfWindow();
    final frame = monitor.workPhysical.inflate(
      _maximizedOverhang * monitor.scale,
    );
    windowPhysical = Rect.fromLTWH(
      frame.left,
      frame.top,
      math.max(frame.width, minimumLogical.width * windowScale),
      math.max(frame.height, minimumLogical.height * windowScale),
    );
  }

  Future<Rect> getBounds() async {
    calls.add('getBounds');
    return Rect.fromLTWH(
      windowPhysical.left / windowScale,
      windowPhysical.top / windowScale,
      windowPhysical.width / windowScale,
      windowPhysical.height / windowScale,
    );
  }

  Future<void> setBounds(Rect bounds) async {
    calls.add('setBounds');
    windowPhysical = Rect.fromLTWH(
      bounds.left * windowScale,
      bounds.top * windowScale,
      bounds.width * windowScale,
      bounds.height * windowScale,
    );
    settleDpi();
  }

  Future<void> setMinimumSize(Size size) async {
    calls.add('setMinimumSize');
    minimumLogical = size;
  }

  Future<bool> isMaximized() async {
    calls.add('isMaximized');
    return maximized;
  }

  Future<bool> isMinimized() async {
    calls.add('isMinimized');
    return false;
  }

  Future<bool> isFullScreen() async {
    calls.add('isFullScreen');
    return false;
  }

  Future<void> maximize() async {
    calls.add('maximize');
    _restoreRect = windowPhysical;
    maximized = true;
    _maximize();
  }

  Future<void> unmaximize() async {
    calls.add('unmaximize');
    maximized = false;
    windowPhysical = _restoreRect ?? windowPhysical;
  }

  /// screen_retriever_windows: rcWork divided by the monitor's own scale.
  Future<List<Display>> getAllDisplays() async => [
    for (final monitor in monitors) _display(monitor),
  ];

  Display _display(_Monitor monitor) {
    final logical = _scale(monitor.workPhysical, 1 / monitor.scale);
    return Display(
      id: monitor.id,
      name: monitor.id,
      size: Size(
        logical.width.roundToDouble(),
        logical.height.roundToDouble(),
      ),
      visiblePosition: Offset(
        logical.left.roundToDouble(),
        logical.top.roundToDouble(),
      ),
      visibleSize: Size(
        logical.width.roundToDouble(),
        logical.height.roundToDouble(),
      ),
      scaleFactor: monitor.scale,
    );
  }
}

Rect _scale(Rect rect, double scale) => Rect.fromLTWH(
  rect.left * scale,
  rect.top * scale,
  rect.width * scale,
  rect.height * scale,
);
