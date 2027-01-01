import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/state/web_arrival.dart';
import 'package:chessever/desktop/auth/desktop_guest_gate.dart';
import 'package:chessever/desktop/auth/desktop_guest_interaction_gate.dart';
import 'package:chessever/desktop/auth/desktop_welcome_screen.dart';
import 'package:chessever/web/auth_return_location.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/web/web_url_sync_lifecycle.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart'
    show openDesktopWebLocation;
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/shell/desktop_shell.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/mandatory_update_gate.dart';
import 'package:chessever/desktop/widgets/desktop_window_frame.dart';
import 'package:chessever/repository/authentication/auth_repository.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

/// What the root of the main desktop window shows.
enum DesktopAuthGateView { loading, welcome, shell }

/// Progress of the automatic guest (anonymous) session for this launch.
enum DesktopGuestBootstrap { idle, inFlight, failed }

/// Root content widget for the main desktop window.
///
/// ChessEver Desktop is free to use. Guests and signed-in free users reach
/// the same shell as subscribers; premium decisions happen per feature, never
/// at the entrance, and entitlement refreshes, purchases, expiry or a network
/// failure never swap the shell out for a wall.
///
/// 1. **Restoring** the persisted session: a short loading frame.
/// 2. **Any browser visitor or native session** → [DesktopShell].
/// 3. **No session on native launch** → a guest session is created automatically.
/// 4. **Native sign-out, or guest creation failed** → [DesktopWelcomeScreen],
///    which also offers "Continue as guest" on native builds.
class DesktopAuthGate extends HookConsumerWidget {
  const DesktopAuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!DesktopSupabaseInit.isInitialized) {
      // No backend available: surface the shell so panes can still be
      // developed locally.
      return const DesktopGuestInteractionGate(child: DesktopShell());
    }

    final auth = Supabase.instance.client.auth;
    final initialSession = auth.currentSession;
    // On web, visitors and non-expired sessions need no async network refresh
    // before mounting the shell, avoiding a wasted loading frame on cold boot.
    final needsInitialRestore =
        !kIsWeb || (initialSession != null && initialSession.isExpired);
    final session = useState<Session?>(initialSession);
    final restoring = useState<bool>(needsInitialRestore);
    final bootstrap = useState<DesktopGuestBootstrap>(
      DesktopGuestBootstrap.idle,
    );
    final signedOutThisRun = useRef<bool>(false);
    final container = ProviderScope.containerOf(context, listen: false);

    Future<void> startGuestSession() async {
      if (kIsWeb) return;
      if (bootstrap.value == DesktopGuestBootstrap.inFlight) return;
      // Never mint a second guest while any user (anonymous or not) exists.
      if (auth.currentUser != null) return;
      bootstrap.value = DesktopGuestBootstrap.inFlight;
      // authStateProvider auto-disposes; hold it for the length of the call.
      final keepAlive = container.listen(authStateProvider, (_, _) {});
      try {
        await container.read(authStateProvider.notifier).signInAnonymously();
        if (context.mounted) bootstrap.value = DesktopGuestBootstrap.idle;
      } catch (e, st) {
        ErrorReporter.report(e, stackTrace: st, tag: 'auth.guest_bootstrap');
        if (context.mounted) bootstrap.value = DesktopGuestBootstrap.failed;
      } finally {
        keepAlive.close();
      }
    }

    useEffect(() {
      var disposed = false;
      void syncAnalyticsIdentity(Session? current) {
        final user = current?.user;
        syncWebAnalyticsAccount(user?.id, anonymous: user?.isAnonymous ?? true);
        AnalyticsService.instance.setWindowsUserId(
          user != null && !user.isAnonymous ? user.id : null,
        );
      }

      syncAnalyticsIdentity(auth.currentSession);
      final sub = auth.onAuthStateChange.listen(
        (event) {
          syncAnalyticsIdentity(event.session);
          if (kIsWeb &&
              event.session != null &&
              !event.session!.user.isAnonymous) {
            restoreWebAuthReturnLocation();
          }
          if (!restoring.value && event.event == AuthChangeEvent.signedOut) {
            signedOutThisRun.value = true;
          }
          if (event.session != null &&
              bootstrap.value == DesktopGuestBootstrap.failed) {
            // A session supersedes the earlier guest failure, so a later
            // sign-out does not repeat that message on the welcome screen.
            bootstrap.value = DesktopGuestBootstrap.idle;
          }
          session.value = event.session;
        },
        onError: (Object error, StackTrace stack) {
          ErrorReporter.report(
            error,
            stackTrace: stack,
            tag: 'auth.session_listener',
          );
        },
      );

      if (!needsInitialRestore) {
        if (kIsWeb &&
            initialSession != null &&
            !initialSession.user.isAnonymous) {
          restoreWebAuthReturnLocation();
        }
      } else {
        unawaited(
          Future<void>(() async {
            final restoredSession = await _restoreDesktopSession();
            if (disposed) return;
            if (kIsWeb &&
                restoredSession != null &&
                !restoredSession.user.isAnonymous) {
              restoreWebAuthReturnLocation();
            }
            session.value = restoredSession;
            restoring.value = false;
            if (shouldBootstrapDesktopGuest(
              hasSession: restoredSession != null,
              hasCurrentUser: auth.currentUser != null,
              signedOutThisRun: signedOutThisRun.value,
              bootstrap: bootstrap.value,
              isWeb: kIsWeb,
            )) {
              await startGuestSession();
            }
          }),
        );
      }

      return () {
        disposed = true;
        syncWebAnalyticsAccount(null, anonymous: true);
        unawaited(sub.cancel());
      };
    }, const []);

    // Keep history attached across sign-in and sign-out. OAuth return hints
    // are restored before the first incoming location is dispatched.
    final browserAdmitted = kIsWeb && !restoring.value;
    useEffect(() {
      if (!kIsWeb) return null;
      if (!browserAdmitted) {
        stopWebUrlSync();
        return null;
      }
      var disposed = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!disposed && context.mounted) unawaited(startWebUrlSync(container));
      });
      // WebUrlSync shows the arrival page once routed; should routing never
      // finish, show the default page rather than none.
      final fallback = Timer(const Duration(seconds: 6), () {
        if (!disposed) {
          container.read(webArrivalPendingProvider.notifier).state = false;
        }
      });
      return () {
        disposed = true;
        fallback.cancel();
        stopWebUrlSync();
      };
    }, [browserAdmitted, container]);

    switch (resolveDesktopAuthGateView(
      restoring: restoring.value,
      hasSession:
          session.value != null &&
          (!kIsWeb || !session.value!.user.isAnonymous),
      bootstrap: bootstrap.value,
    )) {
      case DesktopAuthGateView.loading:
        return const DesktopStandaloneWindowChrome(child: _GateLoading());
      case DesktopAuthGateView.welcome:
        return DesktopStandaloneWindowChrome(
          child: DesktopWelcomeScreen(
            onContinueAsGuest: kIsWeb ? null : startGuestSession,
            guestFailed: bootstrap.value == DesktopGuestBootstrap.failed,
          ),
        );
      case DesktopAuthGateView.shell:
        if (kIsWeb) {
          return MandatoryUpdateGate(
            child: HolidayStripLayout(
              hidden:
                  ref.watch(
                    desktopWebLocationProvider.select(isHolidayStripFree),
                  ) ||
                  isCompactWebLayout(context) &&
                      ref.watch(activeRankingsFocusProvider),
              modalDepth: DesktopGuestGateObserver.instance.modalDepth,
              // Premium and Gift Premium open in place, as the sidebar's
              // Premium entry does, instead of reloading the whole app.
              openLink: (uri) {
                unawaited(
                  openDesktopWebLocation(
                    uri,
                    ProviderScope.containerOf(context, listen: false),
                  ),
                );
              },
              child: const DesktopShell(),
            ),
          );
        }
        return const MandatoryUpdateGate(
          child: DesktopGuestGateListener(
            promptOnFirstEntry: false,
            child: DesktopGuestInteractionGate(child: DesktopShell()),
          ),
        );
    }
  }
}

/// Routing for the main window. Subscription state is deliberately absent:
/// the entrance never depends on entitlement.
@visibleForTesting
DesktopAuthGateView resolveDesktopAuthGateView({
  required bool restoring,
  required bool hasSession,
  required DesktopGuestBootstrap bootstrap,
  bool isWeb = kIsWeb,
}) {
  if (restoring) return DesktopAuthGateView.loading;
  if (isWeb || hasSession) return DesktopAuthGateView.shell;
  if (bootstrap == DesktopGuestBootstrap.inFlight) {
    return DesktopAuthGateView.loading;
  }
  return DesktopAuthGateView.welcome;
}

/// Browser visitors can browse without creating an account.
/// On native builds, a guest is created automatically only on launch with no user at
/// all. After an explicit sign-out the user chose to leave, so the welcome
/// screen is shown and a guest is created only if they ask for it.
@visibleForTesting
bool shouldBootstrapDesktopGuest({
  required bool hasSession,
  required bool hasCurrentUser,
  required bool signedOutThisRun,
  required DesktopGuestBootstrap bootstrap,
  bool isWeb = kIsWeb,
}) {
  if (isWeb) return false;
  if (hasSession || hasCurrentUser) return false;
  if (signedOutThisRun) return false;
  return bootstrap == DesktopGuestBootstrap.idle;
}

Future<Session?> _restoreDesktopSession() async {
  final auth = Supabase.instance.client.auth;
  final session = auth.currentSession;
  if (session == null) return null;
  if (!session.isExpired) return session;

  try {
    final refreshed = await auth.refreshSession().timeout(
      const Duration(seconds: 6),
    );
    return refreshed.session ?? auth.currentSession;
  } catch (e) {
    if (isLikelyOfflineAuthRefreshFailure(e)) {
      // Keep the cached session mounted while offline. The shell is free, so
      // this no longer depends on a cached entitlement, and signing a guest
      // out here would orphan everything tied to their anonymous user id.
      return session;
    }
    try {
      await auth.signOut();
    } catch (_) {}
    return null;
  }
}

@visibleForTesting
bool isLikelyOfflineAuthRefreshFailure(Object error) {
  // No answer, or a 5xx: the sign-in server is in trouble, it did not refuse
  // this sign-in. Signing out here would reach every open tab.
  if (error is AuthRetryableFetchException) return true;
  final text = error.toString().toLowerCase();
  return text.contains('timeout') ||
      text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('network') ||
      text.contains('connection') ||
      text.contains('connection closed') ||
      text.contains('connection refused') ||
      text.contains('clientexception') ||
      text.contains('xmlhttprequest error');
}

class _GateLoading extends StatelessWidget {
  const _GateLoading();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.chessColors.background,
      alignment: Alignment.center,
      child: SizedBox(
        width: 22,
        height: 22,
        child: DesktopSpinner(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
        ),
      ),
    );
  }
}
