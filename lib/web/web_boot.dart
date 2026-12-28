// Release-mode startup logging mirrors desktop_main.dart: these lines are the
// only signal in the browser console when startup goes wrong.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:cached_network_image/cached_network_image.dart'
    show CachedNetworkImageProvider;
import 'package:flutter/foundation.dart'
    show debugPrint, kDebugMode, kReleaseMode;
import 'package:flutter/services.dart' show BrowserContextMenu;
import 'package:flutter/widgets.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'package:chessever/desktop/services/desktop_updater.dart';
import 'package:chessever/desktop/state/web_arrival.dart';
import 'package:chessever/desktop/state/appearance.dart';
import 'package:chessever/web/board_drag_piece.dart';
import 'package:chessever/web/boot_timings.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/web/web_appearance.dart';
import 'package:chessever/desktop/state/import_jobs.dart';
import 'package:chessever/desktop/auth/desktop_player_profile_access.dart';
import 'package:chessever/desktop/desktop_app.dart';
import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';
import 'package:chessever/desktop/services/converted_database_names.dart';
import 'package:chessever/desktop/services/desktop_env.dart';
import 'package:chessever/desktop/services/desktop_board_window_service.dart';
import 'package:chessever/desktop/services/desktop_push_isolation.dart';
import 'package:chessever/desktop/services/desktop_sentry_filter.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/services/web_picture_in_picture.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/desktop/web_picture_in_picture_host.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/utils/audio_player_service.dart';
import 'package:chessever/utils/chessground_image_cache.dart';
import 'package:chessever/web/collection_checkout_page.dart';
import 'package:chessever/web/shims/local_sqlite_web.dart'
    show webSqliteWasmUri;
import 'package:chessever/web/chessconnect_adapter_web.dart';
import 'package:chessever/web/web_file_system.dart';
import 'package:chessever/web/web_image_cache_manager.dart';
import 'package:chessever/web/phone_image_cache.dart';
import 'package:chessever/web/web_storage_notice.dart';
import 'package:chessever/web/web_frame_stats.dart';
import 'package:chessever/web/web_path_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/on_screen_tours.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:web/web.dart' as web;

/// Browser startup for the desktop shell.
///
/// Runs the parts of `desktopMain` that make sense in a tab: SQLite (backed by
/// IndexedDB through sqflite's web factory), Supabase, the same provider
/// overrides, and [DesktopApp]. Window management, multi-window boards, the
/// installer, file-open forwarding, local engines and the local chess library
/// are desktop-only and never start here.
Future<void> runChessEverWeb() async {
  await runZonedGuarded(_boot, (error, stack) {
    WebEvent.featureError.track(WebPlacement.shell);
    print('[web] uncaught error: $error');
    ErrorReporter.report(error, stackTrace: stack, tag: 'web.fatal');
    // A boot that fails before its first frame still sends what it kept.
    _startSentryOnce();
  });
}

Future<void>? _sentryStart;

void _startSentryOnce() => _sentryStart ??= _startSentry();

/// Error reporting for the browser build, with the DSN the desktop app
/// ships (a DSN only accepts events; it grants nothing else).
///
/// Started once ([_startSentryOnce]), after the app's first frame or on an
/// uncaught error before it, and never awaited: the SDK loads its
/// script from Sentry's CDN, which content blockers commonly refuse, and
/// neither startup nor the first screen's downloads should wait on that.
/// Until it is up, [ErrorReporter] keeps its reports
/// ([ErrorReporter.holdUntilSentryStarts]) and index.html keeps the page's
/// uncaught errors; both are sent once it is.
Future<void> _startSentry() async {
  final dsn = DesktopEnv.maybeGet('SENTRY_FLUTTER');
  if (dsn == null || dsn.isEmpty) {
    print('[web] Sentry disabled; SENTRY_FLUTTER not configured');
    _sendEarlyPageErrors();
    ErrorReporter.releaseHeldReports();
    return;
  }
  try {
    await SentryFlutter.init((options) {
      options.dsn = dsn;
      options.environment = kReleaseMode ? 'production-web' : 'debug-web';
      options.sendDefaultPii = false;
      options.tracesSampleRate = 0.0;
      options.enableAutoPerformanceTracing = false;
      options.attachScreenshot = false;
      options.maxBreadcrumbs = 100;
      options.enableAutoSessionTracking = false;
      // Engine and eval paths debugPrint many lines a second, and each one
      // became a breadcrumb built on the main thread. Other breadcrumb
      // sources are unaffected.
      options.enablePrintBreadcrumbs = false;
      options.sampleRate = 1.0;
      options.beforeSend =
          (event, hint) => shouldDropDesktopSentryEvent(event) ? null : event;
    });
    // With print breadcrumbs on, Sentry took debugPrint over outside debug
    // builds and nothing reached the console. Keep the console as it was,
    // without the breadcrumb.
    if (!kDebugMode) debugPrint = _dropDebugPrint;
    print('[web] Sentry ready');
  } catch (e) {
    print('[web] Sentry unavailable: $e');
  }
  _sendEarlyPageErrors();
  ErrorReporter.releaseHeldReports();
}

/// Sends the uncaught errors index.html kept before Sentry's own page
/// handlers were installed, through Sentry's browser SDK, and stops keeping
/// them: from here on those handlers report them. Without the SDK (no DSN, or
/// its script refused) they are dropped, as they were before.
void _sendEarlyPageErrors() {
  final errors = globalContext['__chesseverEarlyErrors'];
  globalContext['__chesseverEarlyErrors'] = null;
  final sentry = globalContext['Sentry'];
  if (errors == null || sentry == null || !sentry.isA<JSObject>()) return;
  try {
    for (final error in (errors as JSArray<JSAny?>).toDart) {
      (sentry as JSObject).callMethod('captureException'.toJS, error);
    }
  } catch (_) {
    // Sentry must never be the cause of a crash.
  }
}

/// Lowers the decoded-image cache on phones and tablets, where WebKit
/// reloads a tab that holds too much memory (see `phone_image_cache.dart`).
void _capImageCacheOnPhones() {
  try {
    final navigator = web.window.navigator;
    final touchFirst = isTouchFirstBrowser(
      coarsePrimaryPointer: web.window.matchMedia('(pointer: coarse)').matches,
      userAgent: navigator.userAgent,
      maxTouchPoints: navigator.maxTouchPoints,
    );
    final cache = PaintingBinding.instance.imageCache;
    final limit = phoneImageCacheLimit(
      touchFirst: touchFirst,
      current: cache.maximumSizeBytes,
    );
    if (limit != null) cache.maximumSizeBytes = limit;
  } catch (_) {
    // Keep Flutter's default budget if the browser refuses the query.
  }
}

/// Asks the server for the database worker's script again, before the browser
/// starts it.
///
/// The script is kept for a day (`DATABASE_WORKER_CACHE` in
/// web_worker/index.js) so that a visit does not wait for it, and not even a
/// hard reload makes Chrome ask for it. A reload is how a reader, or the
/// Update button, asks for the newest version.
Future<void> _refreshDatabaseWorker() async {
  try {
    await () async {
      final response =
          await web.window
              .fetch('sqflite_sw.js'.toJS, web.RequestInit(cache: 'no-cache'))
              .toDart;
      // The browser stores the answer once it has been read.
      await response.arrayBuffer().toDart;
    }().timeout(const Duration(seconds: 3));
  } catch (_) {
    // Offline or slow: the stored script still works, with its own engine.
  }
}

void _dropDebugPrint(String? message, {int? wrapWidth}) {}

Future<void> _boot() async {
  WidgetsFlutterBinding.ensureInitialized();
  installBoardDragPiece();
  // Replace flutter_cache_manager's default web manager (10-slot global queue
  // with no timeout, no cache hits, and unbounded MemoryFileSystem copies) so
  // slow or stalled hosts cannot wedge image loading across the app.
  CachedNetworkImageProvider.defaultCacheManager = WebImageCacheManager();
  _capImageCacheOnPhones();
  // Sentry starts after the first frame (below). Until then reports and
  // framework errors are kept, then sent; Sentry's own handler takes
  // framework errors over when it starts and still calls this one, which by
  // then only prints them.
  ErrorReporter.holdUntilSentryStarts();
  // A boot that stalls before its first frame (a database open that never
  // settles) still starts Sentry and sends what it kept.
  Timer(const Duration(seconds: 10), _startSentryOnce);
  final presentError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (ErrorReporter.isHoldingReports) {
      ErrorReporter.report(
        details.exception,
        stackTrace: details.stack,
        tag: 'web.flutter_error',
      );
    }
    presentError?.call(details);
  };
  // The app has no Flutter routes to mirror; WebUrlSync owns the address bar
  // and history. Flutter's own strategy would add its sentinel entry and
  // answer Back by itself, fighting the entries WebUrlSync pushes.
  setUrlStrategy(null);
  // A return from a collection's Stripe Checkout
  // (/collections/<slug>?purchase=success&session_id=…). Read and strip it
  // before anything routes the address, so WebUrlSync never pins those keys
  // and a reload never replays them. The signed-in shell confirms it.
  PendingCollectionCheckoutReturn.set(takeWebCollectionCheckoutReturn());
  // Right-click belongs to the app, as on desktop: the board draws arrows and
  // rows, cards and panes open their own menus. The browser's menu would
  // cover them, and while it is enabled text fields defer to it instead of
  // showing Flutter's own copy/paste toolbar.
  // Not awaited: nothing below depends on it, and the stopwatch below
  // should time the boot, not this call.
  unawaited(BrowserContextMenu.disableContextMenu());
  print('[web] startup begin');
  // Skwasm rasterizes on a Web Worker only in a cross-origin isolated page
  // (web/_headers sends Document-Isolation-Policy). `false` here means every
  // frame is drawn on the main thread, which is what makes animations stutter.
  print('[web] cross-origin isolated: ${web.window.crossOriginIsolated}');
  final stopwatch = Stopwatch()..start();
  String elapsed() => '${stopwatch.elapsedMilliseconds} ms';
  // Boot step durations for index.html's bucketed web_app_ready timings
  // (numbers only; see docs/web_analytics.md).
  final bootTimings = BootTimings(() => stopwatch.elapsedMilliseconds);

  PathProviderPlatform.instance = WebPathProvider();
  // The theme lives in SharedPreferences (localStorage), not in the stores
  // below: read it alongside them instead of after.
  final themeRead = readThemeMode();

  // Supabase (localStorage/cookies), the IndexedDB file store, and SQLite
  // (IndexedDB via SharedWorker or sqlite3.wasm) use independent stores;
  // warm all three in parallel so none waits behind the others.
  final supabaseInit = bootTimings.recordWhenReady(
    'supabase',
    DesktopSupabaseInit.initialize(),
  );
  final fsInit = () async {
    await WebFileSystem.mount();
    await initializeConvertedDatabaseNames();
    bootTimings.record('fs');
    print('[web] file system mounted (${elapsed()})');
  }();
  final dbInit = () async {
    // The worker-backed factory needs a SharedWorker, which some browsers lack
    // or refuse; the main-thread factory reads the same IndexedDB storage. A
    // browser with no SharedWorker at all (Chrome on Android) goes straight to
    // the main thread instead of waiting for the worker attempt to fail; its
    // SQLite wasm is already preloaded by index.html (scripts/build_web.sh).
    final hasSharedWorker = globalContext.has('SharedWorker');
    databaseFactory = databaseFactoryFfiWeb;
    try {
      if (!hasSharedWorker) throw StateError('no SharedWorker in this browser');
      if (WebFileSystem.isPageReload()) await _refreshDatabaseWorker();
      await AppDatabase.instance.database;
      bootTimings.record('sqlite');
      print('[web] sqlite ready (${elapsed()})');
    } catch (e) {
      print('[web] sqlite worker unavailable ($e); using main thread');
      // This path uses the app's Dart SQLite bindings. The root sqlite3.wasm
      // is paired with the separately compiled sqflite worker.
      databaseFactory = createDatabaseFactoryFfiWeb(
        noWebWorker: true,
        options: SqfliteFfiWebOptions(sqlite3WasmUri: webSqliteWasmUri),
      );
      try {
        await AppDatabase.instance.database;
        bootTimings.record('sqlite');
        print('[web] sqlite ready (main thread, ${elapsed()})');
      } catch (e, stack) {
        print('[web] sqlite warm-up failed: $e');
        ErrorReporter.report(e, stackTrace: stack, tag: 'web.db_warmup');
      }
    }

    // The restored downloads show on the first frame (import jobs).
    await ImportJobStore.preload();
  }();

  await Future.wait([fsInit, dbInit]);

  List<Override> webOverrides() => [
    desktopSubscriptionOverride,
    desktopPlayerProfileGamesOverride,
    forYouGamesPerEventLimitProvider.overrideWithValue(
      kDesktopForYouGamesPerEvent,
    ),
    ...desktopPushIsolationOverrides,
  ];
  final container = ProviderContainer(
    overrides: [
      ...webOverrides(),
      // Hidden tabs stay mounted: tours refresh only while shown on screen.
      onScreenTourRegistryProvider.overrideWithValue(
        OnScreenTourRegistry.followingAppLifecycle(),
      ),
    ],
  );
  // Membership belongs to the tab, not to a widget: see
  // startDesktopMembership.
  startDesktopMembership(container);
  // No page shows until WebUrlSync routes the address (web_url_sync.dart),
  // so a deep link never builds Home and starts its feed first. The auth
  // gate clears it after a while if routing never starts once admitted.
  container.read(webArrivalPendingProvider.notifier).state = true;
  // The arrival page is on screen (routed, or the auth gate's fallback):
  // tell index.html, which takes the preview away then, and start what the
  // first page does not need.
  container.listen<bool>(webArrivalPendingProvider, (previous, pending) {
    if (previous == true && !pending) _arrive();
  });

  container.read(themeModeProvider.notifier).mirror(await themeRead);
  container.listen(
    lightModeProvider,
    (_, light) => applyWebAppearance(web.document, light),
    fireImmediately: true,
  );

  // Picture in picture: the browser's PiP window draws a board with its own
  // providers, as the desktop PiP window does with its own engine.
  WebPictureInPicture.instance.configure(
    mainContainer: container,
    createContainer: () {
      final pip = ProviderContainer(
        overrides: [
          ...webOverrides(),
          // Board windows never prompt about the account.
          desktopWindowRoleProvider.overrideWithValue(
            DesktopWindowRole.detached,
          ),
        ],
      );
      startDesktopMembership(pip);
      return pip;
    },
    onHidden:
        () =>
            container
                .read(desktopBoardWindowServiceProvider)
                .markPictureInPictureHidden(),
    onGameChanged:
        (gameId) => container
            .read(desktopBoardWindowServiceProvider)
            .markPictureInPictureVisible(gameId),
  );

  // Board settings come from SQLite and preload the saved piece set; that
  // overlaps with whatever is left of the Supabase init.
  Future<void> preloadBoard() async {
    try {
      final settings = await container.read(boardSettingsProviderNew.future);
      await ChessgroundImageCache.preloadPieceSet(settings.pieceSet);
      print('[web] piece set ready (${elapsed()})');
    } catch (e, stack) {
      print('[web] piece preload failed: $e');
      ErrorReporter.report(e, stackTrace: stack, tag: 'web.piece_preload');
    }
  }

  // Warm board settings and piece images without blocking the first frame.
  unawaited(preloadBoard());
  final supabaseReady = await supabaseInit;
  _publishBootTimings(bootTimings.values);
  print(
    supabaseReady
        ? '[web] supabase init done (${elapsed()})'
        : '[web] supabase unavailable; starting offline shell',
  );

  print('[web] running app (${elapsed()})');
  runApp(
    WebPictureInPictureHost(
      child: UncontrolledProviderScope(
        container: container,
        child: const DesktopApp(),
      ),
    ),
  );
  WebFrameStats.startIfEnabled();
  installChessconnectAdapter();
  // Error reporting and board sounds wait until the arrival page is shown:
  // Sentry's script and the sounds are downloads that page does not need,
  // and they would compete with its first reads. A boot that never routes
  // (a sign-in that holds the gate) announces its arrival a while after its
  // first frame, so the preview always goes.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    watchWebFileStorage();
    Timer(_arrivalFallback, _arrive);
    // URL routing starts after session restoration for all visitors.
  });
}

/// Hands the boot step durations to index.html's analytics, which buckets
/// them on `web_app_ready`. Only whole milliseconds, under fixed keys.
void _publishBootTimings(Map<String, int> timings) {
  try {
    globalContext['__chesseverBootTimings'] = timings.jsify();
  } catch (_) {
    // Timings are optional.
  }
}

/// How long after the first frame the arrival is announced when routing
/// never announces it. Longer than the auth gate's own 6 s fallback.
const _arrivalFallback = Duration(seconds: 8);

bool _arrived = false;

/// Announces the arrival once: a `chessever-arrival-ready` performance mark
/// and window event (index.html), then the deferred startup work.
///
/// Sent after the frame that draws the arrival page, so the preview never
/// leaves before the page that replaces it has been drawn.
void _arrive() {
  if (_arrived) return;
  _arrived = true;
  final binding = WidgetsBinding.instance;
  binding.addPostFrameCallback((_) {
    try {
      web.window.performance.mark('chessever-arrival-ready');
    } catch (_) {
      // A browser without User Timing still gets the event.
    }
    web.window.dispatchEvent(web.Event('chessever-arrival-ready'));
    _afterArrival();
  });
  binding.ensureVisualUpdate();
}

void _afterArrival() {
  _startSentryOnce();
  unawaited(AudioPlayerService.instance.initializeAndLoadAllAssets());
  // Here it only watches for a newer deploy: the Update button, and the
  // reload of a long-open tab (web_auto_update.dart).
  unawaited(DesktopUpdaterService.instance.initialize());
}
