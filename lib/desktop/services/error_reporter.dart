import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Centralizes error reporting so raw exception details never reach end users
/// or release-mode console output. Always send full diagnostics to Sentry;
/// surface only a generic message to the UI.
class ErrorReporter {
  ErrorReporter._();

  /// Default user-visible message. Localized strings can wrap this if needed.
  static const String genericUserMessage =
      'Something went wrong. Please try again.';

  /// Reports kept while [holdUntilSentryStarts] is in effect.
  static List<({Object error, StackTrace? stackTrace, String? tag})>? _held;

  /// Most reports [_held] keeps; later ones are dropped, as they were before.
  static const int heldLimit = 20;

  /// The browser build starts Sentry after the app's first frame, so its
  /// script does not compete with the first screen. Reports made before that
  /// are kept (up to [heldLimit]) and sent by [releaseHeldReports].
  static void holdUntilSentryStarts() => _held ??= [];

  /// Whether reports are being kept for [releaseHeldReports].
  static bool get isHoldingReports => _held != null;

  /// Sends the reports kept since [holdUntilSentryStarts] and reports
  /// directly from then on. Call it once Sentry is up, or has failed to
  /// start: without Sentry the reports go nowhere, as they always did.
  static void releaseHeldReports() {
    final held = _held;
    _held = null;
    if (held == null) return;
    for (final report in held) {
      _capture(report.error, report.stackTrace, report.tag);
    }
  }

  /// Report an exception. Captures to Sentry unconditionally. Echoes to the
  /// console only in debug builds — release builds never print the raw error
  /// (only an opaque tag, so phase logging still works without leaking).
  static void report(Object error, {StackTrace? stackTrace, String? tag}) {
    final held = _held;
    if (held != null) {
      if (held.length < heldLimit) {
        held.add((error: error, stackTrace: stackTrace, tag: tag));
      }
    } else {
      _capture(error, stackTrace, tag);
    }

    if (kDebugMode) {
      // ignore: avoid_print
      print('[${tag ?? 'error'}] $error');
      if (stackTrace != null) {
        // ignore: avoid_print
        print(stackTrace);
      }
    }
  }

  static void _capture(Object error, StackTrace? stackTrace, String? tag) {
    try {
      unawaited(
        Sentry.captureException(
          error,
          stackTrace: stackTrace,
          withScope: (scope) {
            if (tag != null) scope.setTag('source', tag);
          },
        ).catchError((_) => SentryId.empty()),
      );
    } catch (_) {
      // Sentry must never be the cause of a crash.
    }
  }

  /// Convenience: report + return generic message in one call.
  static String reportAndMessage(
    Object error, {
    StackTrace? stackTrace,
    String? tag,
    String? userMessage,
  }) {
    report(error, stackTrace: stackTrace, tag: tag);
    return userMessage ?? genericUserMessage;
  }
}
