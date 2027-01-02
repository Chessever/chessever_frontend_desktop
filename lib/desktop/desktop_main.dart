import 'package:chessever/desktop/services/window_appearance.dart';
import 'package:chessever/desktop/state/import_jobs.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';

// Release-mode startup logging is intentional here — these are the only
// signals users see when something goes wrong before the window appears.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:developer' show TimelineTask;
import 'dart:io';

import 'package:chessever/desktop/services/converted_database_names.dart';
import 'package:chessever/desktop/services/desktop_sentry_filter.dart';
import 'package:chessever/desktop/services/desktop_push_isolation.dart';
import 'package:chessever/desktop/services/desktop_board_window_readiness.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:country_picker/country_picker.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
// Runs on window_manager's nativeapi-backed legacy bridge.
// ignore_for_file: deprecated_member_use
import 'package:chessever/web/shims/window_manager.dart';

import 'package:chessever/desktop/desktop_board_window_app.dart';
import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/desktop_app.dart';
import 'package:chessever/firebase_options.dart';
import 'package:chessever/desktop/services/billing/desktop_deep_link_listener.dart';
import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';
import 'package:chessever/desktop/services/billing/premium_purchase.dart';
import 'package:chessever/desktop/widgets/collections/collection_purchase_dialog.dart'
    show resumeCollectionCheckoutReturn;
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/services/desktop_board_window_service.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/desktop_db_init.dart';
import 'package:chessever/desktop/services/desktop_env.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/services/desktop_deep_link_router.dart';
import 'package:chessever/desktop/services/desktop_file_open_service.dart';
import 'package:chessever/desktop/services/desktop_picture_in_picture_channel.dart';
import 'package:chessever/desktop/services/raw_pgn_mode_window_link.dart';
import 'package:chessever/desktop/services/toby_window_link.dart';
import 'package:chessever/desktop/state/raw_pgn_mode_sync.dart';
import 'package:chessever/desktop/services/desktop_shutdown_coordinator.dart';
import 'package:chessever/desktop/auth/desktop_player_profile_access.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';
import 'package:chessever/desktop/services/mac_sandbox_file_picker.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/desktop/services/stale_native_asset_cleanup.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/services/auth/desktop_apple_credential_lifecycle.dart';
import 'package:chessever/desktop/services/desktop_ui_stall_monitor.dart';
import 'package:chessever/desktop/services/desktop_updater.dart';
import 'package:chessever/desktop/services/desktop_updater_startup.dart';
import 'package:chessever/desktop/services/desktop_window.dart';
import 'package:chessever/desktop/services/desktop_window_work_area_guard.dart';
import 'package:chessever/desktop/services/window_state_persistence.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/board_picture_in_picture_mode.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_mode_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
import 'package:chessever/utils/audio_player_service.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/on_screen_tours.dart';
import 'package:chessever/utils/foreground_task_scheduler.dart';
import 'package:chessever/utils/host_platform.dart';

/// Stripped-down startup path for the macOS / Windows builds.
///
/// Differs from the mobile `main()` in that it never imports OneSignal,
/// Clarity, AppsFlyer, native-splash, or any other
/// mobile-only plugin; those either have a desktop replacement or are not
/// used on desktop. The shell is brought up first so the rest can land
/// behind a working window.
///
/// Logs use `print()` (not `debugPrint`) so release builds also surface
/// startup progress and any errors that escape the try/catch — release
/// users were seeing only the sqflite warning before.
Future<void> desktopMain({
  List<String> initialArguments = const <String>[],
}) async {
  // Run the WHOLE entrypoint inside one error zone. The Flutter binding is
  // first initialized in here (via _boardWindowPayloadForCurrentEngine ->
  // ensureInitialized) and every runApp below also runs in here, so the
  // binding-init zone and the runApp zone match. Initializing the binding in
  // the root zone first (as we used to) and calling runApp inside a nested
  // runZonedGuarded later is exactly what triggered Flutter's "Zone mismatch"
  // assertion at startup. One zone also means a release-mode crash on any
  // path — board window, primary boot — gets logged before the OS kills us.
  _bootClock.start();
  await runZonedGuarded(() => _desktopEntrypoint(initialArguments), (
    error,
    stack,
  ) {
    _bootLog('fatal error (details sent to Sentry)');
    ErrorReporter.report(error, stackTrace: stack, tag: 'desktop.fatal');
  });
}

Future<void> _desktopEntrypoint(List<String> initialArguments) async {
  final releaseEnvProbe = _releaseEnvProbeArgument(initialArguments);
  if (releaseEnvProbe != null) {
    await _runReleaseEnvProbe(releaseEnvProbe);
    return;
  }

  final boardWindowPayload = await _boardWindowPayloadForCurrentEngine(
    initialArguments,
  );
  await MacSandboxFilePicker.initialize();
  if (boardWindowPayload != null) {
    await _desktopBoardWindowBoot(boardWindowPayload);
    return;
  }

  final forwardedToPrimary = await DesktopFileOpenService.instance
      .forwardToPrimaryIfRunning(initialArguments: initialArguments);
  if (forwardedToPrimary) {
    _bootLog('forwarded launch to running ChessEver instance');
    exit(0);
  }

  await _desktopMainWithSentry(initialArguments: initialArguments);
}

Future<DesktopBoardWindowPayload?> _boardWindowPayloadForCurrentEngine(
  List<String> initialArguments,
) async {
  WidgetsFlutterBinding.ensureInitialized();
  for (final argument in initialArguments) {
    final payload = _tryDecodeBoardWindowPayload(argument);
    if (payload != null) return payload;
  }
  final controller = await _currentWindowController();
  // The primary window has no multi-window engine arguments.
  final payload = _tryDecodeBoardWindowPayload(controller?.arguments);
  if (payload != null) return payload;
  return null;
}

DesktopBoardWindowPayload? _tryDecodeBoardWindowPayload(String? source) {
  if (source == null || source.trim().isEmpty) return null;
  try {
    return DesktopBoardWindowPayload.decode(source);
  } catch (_) {
    return null;
  }
}

const String _releaseEnvProbeFlag = '--verify-release-env';

String? _releaseEnvProbeArgument(List<String> arguments) {
  for (final argument in arguments) {
    if (argument == _releaseEnvProbeFlag ||
        argument.startsWith('$_releaseEnvProbeFlag=')) {
      return argument;
    }
  }
  return null;
}

Future<void> _runReleaseEnvProbe(String argument) async {
  final keys = _releaseEnvProbeKeys(argument);
  final presence = DesktopEnv.releasePresenceFor(keys);
  final missing = presence.entries
      .where((entry) => !entry.value)
      .map((entry) => entry.key)
      .toList(growable: false);

  stdout.writeln(
    jsonEncode(<String, Object>{
      'ok': missing.isEmpty,
      'checked': presence.keys.toList(growable: false),
      'missing': missing,
    }),
  );
  await stdout.flush();

  if (missing.isNotEmpty) {
    exit(78);
  }
  exit(0);
}

List<String> _releaseEnvProbeKeys(String argument) {
  final separator = argument.indexOf('=');
  if (separator == -1 || separator == argument.length - 1) {
    return DesktopEnv.requiredReleaseKeys;
  }

  final keys = argument
      .substring(separator + 1)
      .split(',')
      .map((key) => key.trim())
      .where((key) => key.isNotEmpty)
      .toList(growable: false);
  return keys.isEmpty ? DesktopEnv.requiredReleaseKeys : keys;
}

/// Boot clock, started at the top of [desktopMain] (Dart entry, after the
/// engine has started). Every boot line carries it: `[desktop +123ms] ...`.
final Stopwatch _bootClock = Stopwatch();

void _bootLog(String message) {
  print('[desktop +${_bootClock.elapsedMilliseconds}ms] $message');
}

/// Times one boot step: a log line with its duration, and a timeline span
/// (visible in DevTools and `--trace-startup` profile runs).
Future<T> _bootPhase<T>(String name, Future<T> Function() body) async {
  final task = TimelineTask()..start('desktop.boot.$name');
  final started = _bootClock.elapsedMilliseconds;
  try {
    return await body();
  } finally {
    task.finish();
    _bootLog('[$name] ${_bootClock.elapsedMilliseconds - started}ms');
  }
}

/// This engine's window, asked once. Null where the engine has none.
Future<WindowController?>? _currentWindowControllerFuture;

Future<WindowController?> _currentWindowController() =>
    _currentWindowControllerFuture ??= WindowController.fromCurrentEngine()
        .then<WindowController?>((controller) => controller)
        .catchError((Object _) => null);

Future<void>? _desktopBootFuture;
DesktopShutdownCoordinator? _desktopShutdownCoordinator;

Future<void> _desktopBootOnce({
  List<String> initialArguments = const <String>[],
}) {
  return _desktopBootFuture ??= _desktopBoot(
    initialArguments: initialArguments,
  );
}

Future<void> _desktopMainWithSentry({
  List<String> initialArguments = const <String>[],
}) async {
  if (kDebugMode) {
    await DesktopEnv.loadDebugDotenv();
  }

  final sentryDsn = DesktopEnv.maybeGet('SENTRY_FLUTTER');
  if (sentryDsn == null || sentryDsn.isEmpty) {
    _bootLog('Sentry disabled; SENTRY_FLUTTER not configured');
    await _desktopBootOnce(initialArguments: initialArguments);
    return;
  }

  try {
    // Native crash files go beside the app's data. The default is the current
    // folder, which for a packaged app is a system folder it cannot write to.
    final nativeCrashDirectory =
        isMicrosoftStore
            ? p.join((await getApplicationSupportDirectory()).path, 'crashes')
            : null;
    await SentryFlutter.init(
      (options) {
        options.dsn = sentryDsn;
        options.nativeDatabasePath = nativeCrashDirectory;
        options.environment = kReleaseMode ? 'production' : 'debug';
        options.sendDefaultPii = true;

        // Windows has no native Sentry App Hang or frozen-frame integration.
        // Capture full tracing, interaction context, and screenshots in local
        // debug builds so the custom UI-stall watchdog has useful context.
        final enableDebugFreezeDiagnostics = kDebugMode && hostIsWindows;
        options.tracesSampleRate = enableDebugFreezeDiagnostics ? 1.0 : 0.0;
        options.enableAutoPerformanceTracing = enableDebugFreezeDiagnostics;
        options.enableUserInteractionTracing = enableDebugFreezeDiagnostics;
        options.attachScreenshot = enableDebugFreezeDiagnostics;
        options.maxBreadcrumbs = 100;
        options.enableAutoNativeBreadcrumbs = false;
        options.enableUserInteractionBreadcrumbs = true;
        options.enableAutoSessionTracking = false;
        options.sampleRate = 1.0;
        options.beforeSend =
            (event, hint) => shouldDropDesktopSentryEvent(event) ? null : event;
      },
      appRunner: () => _desktopBootOnce(initialArguments: initialArguments),
    ).timeout(
      const Duration(seconds: 5),
      onTimeout: () async {
        _bootLog('Sentry init timed out; starting app anyway');
        await _desktopBootOnce(initialArguments: initialArguments);
      },
    );
  } catch (e, stack) {
    _bootLog('Sentry init failed; starting app anyway');
    ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.sentry_init');
    await _desktopBootOnce(initialArguments: initialArguments);
  }
}

Future<void> _desktopBoot({
  List<String> initialArguments = const <String>[],
}) async {
  _bootLog('startup begin (${Platform.operatingSystem})');
  if (!(hostIsMacOS || hostIsWindows || hostIsLinux)) {
    throw StateError(
      'desktopMain() called on a non-desktop platform: ${Platform.operatingSystem}',
    );
  }

  WidgetsFlutterBinding.ensureInitialized();
  _bootLog('flutter binding ready');

  // Keep first paint and the established remote search path untouched. The
  // reviewed Memorial JSON is parsed once in a worker isolate after first
  // frame, then searched in memory.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _bootLog('first frame');
    unawaited(warmBundledMemorialPlayerCatalog());
  });

  // SQLite must be initialized before any AppDatabase access.
  initializeDesktopDatabaseFactory();
  _bootLog('sqflite ffi initialized');

  // Local debug builds use .env; release builds receive --dart-define values.
  // Read before Supabase starts below.
  if (kDebugMode) {
    final loadedEnv = await DesktopEnv.loadDebugDotenv();
    _bootLog(
      loadedEnv
          ? '.env loaded from local file (debug)'
          : '⚠️ .env not found (continuing without)',
    );
  }

  // Independent steps run side by side (one zone: these are plain futures).
  // Each catches its own failure so one step never cancels another. Only
  // real dependencies are chained: Firebase before Analytics, and the
  // database before the window's saved bounds.
  final analyticsReady = _bootPhase(
    'firebase+analytics',
    () => _initializeAnalytics(tag: 'desktop.firebase_init'),
  );
  final convertedNamesReady = _bootPhase(
    'converted names',
    initializeConvertedDatabaseNames,
  );
  final databaseReady = _bootPhase('sqlite', () async {
    // Open the local SQLite DB once so the rest of the app can rely on it.
    // Failures here are non-fatal — AppDatabase has internal recovery.
    try {
      await AppDatabase.instance.database;
      _bootLog('sqlite ready');
      // The restored downloads show on the first frame (import jobs).
      await ImportJobStore.preload();
    } catch (e, stack) {
      _bootLog('⚠️ AppDatabase warm-up failed');
      ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.db_warmup');
    }
  });
  final windowReady = _bootPhase('window', () async {
    // Window manager wiring (size, min size, hide-until-ready).
    try {
      await DesktopWindow.initialize();
      _bootLog('window manager initialized');
    } catch (e, stack) {
      _bootLog('⚠️ window manager init failed');
      ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.window_init');
    }
    // The saved bounds live in SQLite.
    await databaseReady;
    // Restore the window's last known position/size. The listener picks up
    // subsequent moves/resizes for next launch.
    try {
      await WindowStatePersistence.instance.restore(
        displays: DesktopWindow.startupDisplays,
      );
      await WindowStatePersistence.instance.startTracking();
      // Keeps the window inside the work area when the display, its scaling
      // or the display set changes after launch.
      await DesktopWindowWorkAreaGuard.instance.start();
      _bootLog('window-state persistence wired');
    } catch (e, stack) {
      _bootLog('⚠️ window-state persistence failed');
      ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.window_state');
    }
  });
  // Supabase brings auth and remote data online. If env is missing the shell
  // still renders so we can develop the UI without the backend.
  final supabaseReady = _bootPhase('supabase', () async {
    var ready = false;
    try {
      ready = await DesktopSupabaseInit.initialize();
    } catch (e, stack) {
      ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.supabase_init');
    }
    if (ready) DesktopAppleCredentialLifecycle.instance.start();
    _bootLog(
      ready
          ? 'supabase init done'
          : '⚠️ supabase unavailable; starting offline shell',
    );
    return ready;
  });
  final startupOpenPathsReady = _bootPhase('file-open service', () async {
    try {
      return await DesktopFileOpenService.instance.start(
        initialArguments: initialArguments,
      );
    } catch (e, stack) {
      ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.file_open');
      return const <String>[];
    }
  });

  await Future.wait<void>([
    analyticsReady,
    convertedNamesReady,
    databaseReady,
    windowReady,
    supabaseReady,
    startupOpenPathsReady,
  ]);
  final startupOpenPaths = await startupOpenPathsReady;
  _bootLog('boot groups done');

  // Do not warm Stockfish on desktop startup. Analysis must remain completely
  // idle until the user explicitly enables the engine from the board rail.
  // Audio assets can still preload after first paint without spawning engine work.
  ForegroundTaskScheduler.schedule(
    key: 'desktop_startup_audio_assets',
    delay: kStartupWarmupDelay + const Duration(seconds: 1),
    task: () async {
      try {
        await AudioPlayerService.instance.initializeAndLoadAllAssets();
      } catch (e, stack) {
        _bootLog('⚠️ audio init failed');
        ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.audio_init');
      }
    },
  );

  // Auto-updater: bootstrap after first frame so the network probe never races
  // the window appearing. The chip in the top bar appears only after a
  // verified update is staged.
  if (DesktopBuildIdentity.current.updatesEnabled) {
    _updaterStartup.schedule();
    // An in-app update cannot remove a framework's symlinks, so a framework
    // that left the app (resqlite) stays behind as a skeleton outside the
    // code seal. Independent of the updater; macOS direct downloads only.
    unawaited(removeStaleMacNativeAssets(log: _bootLog));
  } else {
    _bootLog('production updater disabled for development build');
  }

  _bootLog('creating provider container');
  final container = ProviderContainer(
    // The desktop subscription notifier polls our /entitlement edge
    // function (backed by public.subscriptions, which mirrors both Stripe
    // web and RevenueCat mobile state). Replaces the stub-true override.
    overrides: [
      desktopSubscriptionOverride,
      // Combined player-game filters are Premium on every entry point.
      desktopPlayerProfileGamesOverride,
      forYouGamesPerEventLimitProvider.overrideWithValue(
        kDesktopForYouGamesPerEvent,
      ),
      // Hidden tabs stay mounted: tours refresh only while shown on screen.
      onScreenTourRegistryProvider.overrideWithValue(
        OnScreenTourRegistry.followingAppLifecycle(),
      ),
      // Desktop never builds the shared push settings; see desktop_push_isolation.
      ...desktopPushIsolationOverrides,
    ],
  );
  // Membership belongs to the window, not to a widget: see
  // startDesktopMembership.
  startDesktopMembership(container);
  // Piece images load beside the rest; the first boards on Home wait for
  // network data anyway.
  unawaited(
    _bootPhase(
      'piece preload',
      () => _preloadChessgroundPieceImages(
        container,
        tag: 'desktop.chessground_preload',
      ),
    ),
  );
  _desktopShutdownCoordinator = DesktopShutdownCoordinator(container);
  final currentWindow = await _currentWindowController();
  await Future.wait<void>([
    _bootPhase('pip return channel', () async {
      try {
        await registerPictureInPictureMainWindowHandler(
          onRestoreBoard: (encodedBoardPayload) async {
            final payload = DesktopBoardWindowPayload.decode(
              encodedBoardPayload,
            );
            final args = payload.args;
            if (payload.kind != TabKind.board || args == null) return;
            // Restoring a PiP board hands a board back from another window:
            // the board admits it (or shows its locked surface), no paywall.
            openBoardGameTabFromContainer(
              container,
              args,
              reuseExisting: true,
              focus: true,
              admission: DesktopBoardAdmission.deferred,
            );
          },
          onPictureInPictureDismissed: () async {
            container
                .read(desktopBoardWindowServiceProvider)
                .markPictureInPictureHidden();
          },
          onPictureInPictureGameChanged: (gameId) async {
            container
                .read(desktopBoardWindowServiceProvider)
                .markPictureInPictureVisible(gameId);
          },
        );
        _bootLog('picture-in-picture return channel ready');
      } catch (e, stack) {
        _bootLog('⚠️ picture-in-picture return channel failed');
        ErrorReporter.report(
          e,
          stackTrace: stack,
          tag: 'desktop.pip_return_channel',
        );
      }
    }),
    _bootPhase('shutdown coordinator', () async {
      try {
        await _desktopShutdownCoordinator!.start();
        _bootLog('shutdown coordinator wired');
      } catch (e, stack) {
        _bootLog('⚠️ shutdown coordinator failed');
        ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.shutdown');
      }
    }),
    _bootPhase(
      'appearance',
      () => initializeWindowAppearance(
        container,
        primary: true,
        current: currentWindow,
      ),
    ),
    _bootPhase(
      'toby window link',
      () => initializeWindowToby(
        container,
        primary: true,
        current: currentWindow,
      ),
    ),
    _bootPhase(
      'raw pgn window link',
      () => listenForRawPgnModeFlips(
        (reader, value) => takeRawPgnModeFlip(container, reader, value),
        onSettle: () => settleRawPgnMode(container),
      ),
    ),
  ]);

  DesktopFileOpenService.instance.listenForOpenPaths(
    (paths) => unawaited(
      container.read(desktopAttachmentDeliveryProvider).deliverFiles(() async {
        try {
          if (await windowManager.isMinimized()) await windowManager.restore();
          await windowManager.show();
          await windowManager.focus();
        } catch (e, stack) {
          // The file opens in any case.
          ErrorReporter.report(
            e,
            stackTrace: stack,
            tag: 'desktop.file_window',
          );
        }
        await _openLocalChessPaths(container, paths, 'Opened local files');
      }).catchError((Object e, StackTrace stack) {
        ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.file_open');
      }),
    ),
    initialPaths: startupOpenPaths,
  );

  // Listen for desktop app links. Billing keeps the existing entitlement
  // refresh path; broadcast website links route into a desktop tournament tab.
  void openLink(Uri uri) {
    if (uri.scheme == DesktopBuildIdentity.current.urlScheme &&
        uri.host == 'billing') {
      switch (uri.path) {
        case '/success':
        case '/portal-return':
          if (uri.path == '/success') {
            PremiumCheckoutReturns.instance.add(PremiumCheckoutReturn.paid);
          }
          AnalyticsService.instance.trackEventDetached(
            'Desktop Billing Deep Link Received',
            properties: {'billing_path': uri.path, 'outcome': 'success'},
          );
          // ignore: discarded_futures
          DesktopSubscriptionNotifier.current?.refreshFromBackend(
            forceSessionRefresh: true,
          );
          break;
        case '/collection-success':
        case '/collection-cancel':
          // A collection bought through Stripe Checkout. The open buy
          // dialog takes the link; otherwise it is confirmed here. Either
          // way only the server's confirm answer unlocks or celebrates.
          final link = routeDesktopCollectionCheckoutLink(
            uri,
            resume:
                (link) =>
                    unawaited(resumeCollectionCheckoutReturn(container, link)),
          );
          AnalyticsService.instance.trackEventDetached(
            'Desktop Billing Deep Link Received',
            properties: {
              'billing_path': uri.path,
              'outcome':
                  link == null
                      ? 'invalid'
                      : link.succeeded
                      ? 'collection_success'
                      : 'collection_cancel',
            },
          );
          break;
        case '/cancel':
          AnalyticsService.instance.trackEventDetached(
            'Desktop Billing Deep Link Received',
            properties: {'billing_path': uri.path, 'outcome': 'cancel'},
          );
          PremiumCheckoutReturns.instance.add(PremiumCheckoutReturn.canceled);
          break;
        default:
          AnalyticsService.instance.trackEventDetached(
            'Desktop Billing Deep Link Received',
            properties: {'billing_path': uri.path, 'outcome': 'unknown'},
          );
          break;
      }
      return;
    }
    unawaited(container.read(desktopAttachmentDeliveryProvider).deliver(uri));
  }

  PremiumPurchases.instance.bringToFront = () async {
    await windowManager.show();
    await windowManager.focus();
  };
  // ignore: discarded_futures
  DesktopDeepLinkListener.instance.start(onLink: openLink);
  // Windows and Linux: a second launch hands its links over and exits.
  DesktopFileOpenService.instance.listenForForwardedLinks((uri) async {
    await windowManager.show();
    await windowManager.focus();
    openLink(uri);
  });
  for (final uri in desktopDeepLinkUrisFromArguments(initialArguments)) {
    AnalyticsService.instance.trackEventDetached(
      'Desktop Launch Deep Link Detected',
      properties: {
        'scheme': uri.scheme,
        'host': uri.host,
        'path_segment_count': uri.pathSegments.length,
      },
    );
    unawaited(container.read(desktopAttachmentDeliveryProvider).deliver(uri));
  }

  _bootLog('running app');
  runApp(
    SentryWidget(
      child: UncontrolledProviderScope(
        container: container,
        child: const DesktopApp(),
      ),
    ),
  );
  DesktopUiStallMonitor.instance.start();

  // Profile-only frame instrumentation. Surfaces any frame that blew the
  // 120 fps budget (8.3 ms), split into UI-thread build time vs raster-thread
  // time so we can tell *which* thread is the bottleneck before optimizing.
  // Compiled out of release builds.
  if (kProfileMode) {
    WidgetsBinding.instance.addTimingsCallback((timings) {
      for (final timing in timings) {
        final buildMs = timing.buildDuration.inMicroseconds / 1000.0;
        final rasterMs = timing.rasterDuration.inMicroseconds / 1000.0;
        final totalMs = buildMs + rasterMs;
        if (totalMs > 8.3) {
          print(
            '[frame] ${totalMs.toStringAsFixed(1)}ms '
            '(build ${buildMs.toStringAsFixed(1)} + raster ${rasterMs.toStringAsFixed(1)})'
            '${totalMs > 16.6 ? '  <<DROPPED BELOW 60FPS' : ''}',
          );
        }
      }
    });
  }
}

Future<void> _desktopBoardWindowBoot(DesktopBoardWindowPayload payload) async {
  _bootLog('board window startup begin');
  WidgetsFlutterBinding.ensureInitialized();
  // No Firebase here: Analytics runs in the primary window only, and the
  // native SDK (macOS) is configured once per process there.
  initializeDesktopDatabaseFactory();
  if (kDebugMode) {
    await DesktopEnv.loadDebugDotenv();
  }
  // Independent steps side by side, each catching its own failure.
  await Future.wait<void>([
    _bootPhase('board window: window', () async {
      try {
        await DesktopWindow.initialize(
          pictureInPicture: payload.pictureInPicture,
        );
        await windowManager.setTitle(payload.title);
      } catch (e, stack) {
        ErrorReporter.report(
          e,
          stackTrace: stack,
          tag: 'desktop.board_window.window_init',
        );
      }
    }),
    _bootPhase('board window: sqlite', () async {
      try {
        await AppDatabase.instance.database;
      } catch (e, stack) {
        _bootLog('⚠️ board window sqlite warm-up failed');
        ErrorReporter.report(
          e,
          stackTrace: stack,
          tag: 'desktop.board_window.db_warmup',
        );
      }
    }),
    _bootPhase('board window: supabase', () async {
      var ready = false;
      try {
        ready = await DesktopSupabaseInit.initialize();
      } catch (e, stack) {
        ErrorReporter.report(
          e,
          stackTrace: stack,
          tag: 'desktop.board_window.supabase_init',
        );
      }
      _bootLog(
        ready
            ? 'board window supabase init done'
            : '⚠️ board window supabase unavailable',
      );
      if (ready) DesktopAppleCredentialLifecycle.instance.start();
    }),
  ]);

  final container = ProviderContainer(
    overrides: [
      desktopSubscriptionOverride,
      // Combined player-game filters are Premium on every entry point.
      desktopPlayerProfileGamesOverride,
      forYouGamesPerEventLimitProvider.overrideWithValue(
        kDesktopForYouGamesPerEvent,
      ),
      // Board engines never prompt about the account; see DesktopWindowRole.
      desktopWindowRoleProvider.overrideWithValue(DesktopWindowRole.detached),
      // Desktop never builds the shared push settings; see desktop_push_isolation.
      ...desktopPushIsolationOverrides,
    ],
  );
  startDesktopMembership(container);
  container.read(boardPictureInPictureModeProvider.notifier).state =
      payload.pictureInPicture;
  // Awaited here: the board is this window's first frame.
  await _bootPhase(
    'board window: piece preload',
    () => _preloadChessgroundPieceImages(
      container,
      tag: 'desktop.board_window.chessground_preload',
    ),
  );
  final boardArgs = payload.args;
  final tabId =
      payload.kind == TabKind.board && boardArgs != null
          ? openBoardGameTabFromContainer(
            container,
            boardArgs,
            reuseExisting: false,
            focus: true,
            // Detached boot: membership is still loading here. The board
            // admits or locks itself once it resolves; nothing is fetched
            // for a locked game.
            admission: DesktopBoardAdmission.deferred,
          )
          : container
              .read(desktopTabsProvider.notifier)
              .open(
                payload.kind,
                title: payload.title,
                subtitle: payload.subtitle,
                reuseExisting: false,
                focus: true,
              );
  payload.restoreBoardSession(container, tabId);
  _restoreDetachedTabMetadata(container, tabId, payload);
  final transferId = payload.detachTransferId;
  final currentWindow = await _currentWindowController();
  if (transferId != null && !payload.pictureInPicture) {
    final controller =
        currentWindow ?? await WindowController.fromCurrentEngine();
    await registerDetachedBoardReadyHandler(
      controller: controller,
      transferId: transferId,
    );
  }
  if (payload.pictureInPicture) {
    try {
      final controller =
          currentWindow ?? await WindowController.fromCurrentEngine();
      await registerPictureInPictureWindowHandler(
        controller: controller,
        onReplaceBoard: (encodedBoardPayload) async {
          final replacement = DesktopBoardWindowPayload.decode(
            encodedBoardPayload,
          );
          final replacementArgs = replacement.args;
          if (!replacement.pictureInPicture ||
              replacement.kind != TabKind.board ||
              replacementArgs == null) {
            throw const FormatException(
              'PiP replacement must contain a PiP board payload',
            );
          }
          openBoardGameTabFromContainer(
            container,
            replacementArgs,
            reuseExisting: false,
            focus: true,
            replaceActive: true,
            admission: DesktopBoardAdmission.deferred,
          );
          await windowManager.setTitle(replacement.title);
        },
      );
      _bootLog('picture-in-picture child channel ready');
    } catch (e, stack) {
      _bootLog('⚠️ picture-in-picture child channel failed');
      ErrorReporter.report(
        e,
        stackTrace: stack,
        tag: 'desktop.pip_child_channel',
      );
    }
  }
  await initializeWindowAppearance(
    container,
    primary: false,
    current: currentWindow,
  );
  await initializeWindowToby(container, primary: false, current: currentWindow);
  _bootLog('board window running app');
  runApp(
    SentryWidget(
      child: UncontrolledProviderScope(
        container: container,
        child: DesktopBoardWindowApp(payload: payload, tabId: tabId),
      ),
    ),
  );
  DesktopUiStallMonitor.instance.start();
}

/// Firebase backs Analytics on macOS only (Windows sends through its own
/// relay, Linux has no Firebase options), so other platforms skip it and its
/// failure report. Analytics starts once Firebase is settled.
Future<void> _initializeAnalytics({required String tag}) async {
  if (hostIsMacOS) await _initializeFirebase(tag: tag);
  try {
    await AnalyticsService.instance.initialize();
  } catch (e, stack) {
    _bootLog('⚠️ analytics init failed');
    ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.analytics_init');
  }
}

Future<void> _initializeFirebase({required String tag}) async {
  if (Firebase.apps.isNotEmpty) {
    await _configureStoreAnalytics();
    _bootLog('firebase already initialized');
    return;
  }

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    await _configureStoreAnalytics();
    _bootLog('firebase init done');
  } on UnsupportedError catch (e, stack) {
    _bootLog('firebase unavailable on this platform: $e');
    ErrorReporter.report(e, stackTrace: stack, tag: tag);
  } catch (e, stack) {
    _bootLog('firebase init failed; starting without Firebase');
    ErrorReporter.report(e, stackTrace: stack, tag: tag);
  }
}

Future<void> _configureStoreAnalytics() async {
  if (!isMacAppStore) return;
  try {
    await FirebaseAnalytics.instance.setConsent(
      adStorageConsentGranted: false,
      adUserDataConsentGranted: false,
      adPersonalizationSignalsConsentGranted: false,
    );
  } catch (_) {
    // If this SDK cannot enforce the store build's advertising policy, stop
    // collection instead of falling back to permissive persisted settings.
    await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(false);
  }
}

Future<void> _preloadChessgroundPieceImages(
  ProviderContainer container, {
  required String tag,
}) async {
  try {
    // Board settings preload the saved piece set while they load; nothing
    // else is fetched here.
    final settings = await container.read(boardSettingsProviderNew.future);
    _bootLog('chessground pieces cached (${settings.pieceSet.label})');
  } catch (e, stack) {
    _bootLog('⚠️ chessground piece cache preload failed');
    ErrorReporter.report(e, stackTrace: stack, tag: tag);
  }
}

void _restoreDetachedTabMetadata(
  ProviderContainer container,
  String tabId,
  DesktopBoardWindowPayload payload,
) {
  switch (payload.kind) {
    case TabKind.rankings:
      final path = payload.metadata['path'];
      final uri = path is String ? Uri.tryParse(path) : null;
      final location = uri == null ? null : parseRankingsLocation(uri);
      if (location != null) setRankingsLocation(container, tabId, location);

    case TabKind.events:
      final path = payload.metadata['path'];
      final uri = path is String ? Uri.tryParse(path) : null;
      if (uri != null) {
        container
            .read(eventDirectoryByTabProvider.notifier)
            .update((values) => {...values, tabId: parseEventDirectory(uri)});
      }
    case TabKind.eventDetail:
      final path = payload.metadata['path'];
      final uri = path is String ? Uri.tryParse(path) : null;
      final location = uri == null ? null : parseEventLocation(uri);
      if (location != null) {
        container
            .read(eventLocationByTabProvider.notifier)
            .update((values) => {...values, tabId: location});
      }

    case TabKind.tournamentDetail:
      final tournament = _tournamentFromMetadata(payload.metadata);
      if (tournament == null) return;
      container.read(tournamentByTabIdProvider.notifier).update((existing) {
        return <String, GroupEventCardModel>{...existing, tabId: tournament};
      });
      container
          .read(selectedBroadcastModelProvider.notifier)
          .state = GroupBroadcast(
        id: tournament.id,
        createdAt: DateTime.now(),
        name: tournament.title,
        search: const <String>[],
      );
    case TabKind.playerProfile:
      final args = _playerProfileArgsFromMetadata(payload.metadata);
      if (args == null) return;
      container.read(playerProfileByTabIdProvider.notifier).update((existing) {
        return <String, PlayerProfileArgs>{...existing, tabId: args};
      });
    case TabKind.countrymen:
      _restoreCountrymenMetadata(container, payload.metadata);
    default:
      return;
  }
}

void _restoreCountrymenMetadata(
  ProviderContainer container,
  Map<String, Object?> json,
) {
  final country = _countryFromMetadata(json);
  if (country != null) {
    container.read(temporaryCountryProvider.notifier).state = country;
  }
  final mode = _countrymenModeFromMetadata(json['countrymenMode']);
  if (mode != null) {
    container.read(selectedCountrymenModeProvider.notifier).state = mode;
  }
}

GroupEventCardModel? _tournamentFromMetadata(Map<String, Object?> json) {
  final id = json['id']?.toString().trim() ?? '';
  final title = json['title']?.toString().trim() ?? '';
  if (id.isEmpty || title.isEmpty) return null;
  return GroupEventCardModel(
    id: id,
    title: title,
    dates: json['dates']?.toString() ?? '',
    maxAvgElo: _int(json['maxAvgElo']),
    timeUntilStart: json['timeUntilStart']?.toString() ?? '',
    tourEventCategory: _tourEventCategory(json['tourEventCategory']),
    timeControl: json['timeControl']?.toString() ?? '',
    endDate: _date(json['endDate']),
    startDate: _date(json['startDate']),
    location: _nullableString(json['location']),
    searchTerms:
        json['searchTerms'] is List
            ? [
              for (final term in json['searchTerms'] as List)
                if (term != null) term.toString(),
            ]
            : const <String>[],
    eventSource: _eventSource(json['eventSource']),
  );
}

PlayerProfileArgs? _playerProfileArgsFromMetadata(Map<String, Object?> json) {
  final playerName = json['playerName']?.toString().trim() ?? '';
  if (playerName.isEmpty) return null;
  return PlayerProfileArgs(
    playerName: playerName,
    fideId: _nullableInt(json['fideId']),
    title: _nullableString(json['title']),
    federation: _nullableString(json['federation']),
    rating: _nullableInt(json['rating']),
    dataSource: _playerProfileDataSource(json['dataSource']),
    gamebasePlayerId: _nullableString(json['gamebasePlayerId']),
    memorialSourceIdentity: _nullableString(json['memorialSourceIdentity']),
    memorialRouteId: _nullableString(json['memorialRouteId']),
  );
}

Country? _countryFromMetadata(Map<String, Object?> json) {
  final service = CountryService();
  final countryCode = _nullableString(json['countryCode']);
  if (countryCode != null) {
    final country = service.findByCode(countryCode);
    if (country != null) return country;
  }
  final countryName = _nullableString(json['countryName']);
  if (countryName != null) {
    return service.findByName(countryName);
  }
  return null;
}

CountrymenScreenMode? _countrymenModeFromMetadata(Object? value) {
  final name = value?.toString();
  for (final mode in CountrymenScreenMode.values) {
    if (mode.name == name) return mode;
  }
  return null;
}

String? _nullableString(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

int _int(Object? value) => _nullableInt(value) ?? 0;

int? _nullableInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

DateTime? _date(Object? value) {
  final text = value?.toString();
  return text == null || text.isEmpty ? null : DateTime.tryParse(text);
}

TourEventCategory _tourEventCategory(Object? value) {
  final name = value?.toString();
  for (final category in TourEventCategory.values) {
    if (category.name == name) return category;
  }
  return TourEventCategory.completed;
}

EventSource _eventSource(Object? value) {
  final name = value?.toString();
  for (final source in EventSource.values) {
    if (source.name == name) return source;
  }
  return EventSource.lichessBroadcast;
}

PlayerProfileDataSource _playerProfileDataSource(Object? value) {
  final name = value?.toString();
  for (final source in PlayerProfileDataSource.values) {
    if (source.name == name) return source;
  }
  return PlayerProfileDataSource.twic;
}

Future<void> _openLocalChessPaths(
  ProviderContainer container,
  List<String> paths,
  String sourceLabel,
) async {
  if (paths.isEmpty) return;
  AnalyticsService.instance.trackEventDetached(
    'Local Chess Files Open Requested',
    properties: {
      'source': sourceLabel,
      'file_count': paths.length,
      'extensions': _pathExtensions(paths),
    },
  );
  try {
    final opened = await container
        .read(localChessLibraryProvider.notifier)
        .openPaths(paths, sourceLabel: sourceLabel);
    if (!opened) {
      AnalyticsService.instance.trackEventDetached(
        'Local Chess Files Open Failed',
        properties: {
          'source': sourceLabel,
          'file_count': paths.length,
          'reason': 'not_activated',
        },
      );
      _bootLog('⚠️ local file open was not activated');
      return;
    }
    final state = container.read(localChessLibraryProvider);
    final path = state.selectedPath;
    if (path == null || path.isEmpty) {
      container.read(desktopTabsProvider.notifier).open(TabKind.library);
      AnalyticsService.instance.trackEventDetached(
        'Local Chess Files Opened',
        properties: {
          'source': sourceLabel,
          'file_count': paths.length,
          'destination': 'library',
          'extensions': _pathExtensions(paths),
        },
      );
      _bootLog('opened ${paths.length} local chess path(s) in Library');
      return;
    }
    final workspacePath = localDatabaseWorkspacePath(state.source, path);

    openDatabaseWorkspaceTabForContainer(
      container,
      DatabaseWorkspaceArgs.local(
        localPath: workspacePath,
        title: localDatabaseWorkspaceTitle(state.source, workspacePath),
      ),
    );
    _bootLog('opened ${paths.length} local chess path(s) in database tab');
    AnalyticsService.instance.trackEventDetached(
      'Local Chess Files Opened',
      properties: {
        'source': sourceLabel,
        'file_count': paths.length,
        'destination': 'database_workspace',
        'extensions': _pathExtensions(paths),
      },
    );
  } catch (e, stack) {
    AnalyticsService.instance.trackEventDetached(
      'Local Chess Files Open Failed',
      properties: {
        'source': sourceLabel,
        'file_count': paths.length,
        'reason': 'exception',
      },
    );
    _bootLog('⚠️ local file open failed');
    ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.local_open');
  }
}

List<String> _pathExtensions(Iterable<String> paths) {
  final extensions = <String>{};
  for (final path in paths) {
    final filename = path.split(Platform.pathSeparator).last;
    final dot = filename.lastIndexOf('.');
    if (dot <= 0 || dot == filename.length - 1) continue;
    extensions.add(filename.substring(dot + 1).toLowerCase());
  }
  final sorted = extensions.toList()..sort();
  return sorted;
}

/// Kept for the life of the process: it listens for the app coming back to
/// the foreground until the updater has started.
final DesktopUpdaterStartup _updaterStartup = DesktopUpdaterStartup(
  firstDelay: kStartupWarmupDelay + const Duration(seconds: 2),
  start: () async {
    try {
      await DesktopUpdaterService.instance.initialize();
    } catch (e, stack) {
      _bootLog('⚠️ auto-updater init failed');
      ErrorReporter.report(e, stackTrace: stack, tag: 'desktop.updater_init');
    }
  },
);
