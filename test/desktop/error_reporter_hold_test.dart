import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

// The browser build starts Sentry after its first frame
// (lib/web/web_boot.dart). Reports made before then are kept and sent once
// it starts, instead of going to a Sentry that is not there yet.
void main() {
  final sent = <SentryEvent>[];

  setUp(() async {
    sent.clear();
    await Sentry.init((options) {
      options.dsn = 'https://public@example.invalid/1';
      options.beforeSend = (event, hint) {
        sent.add(event);
        return null;
      };
    });
  });

  tearDown(() async {
    ErrorReporter.releaseHeldReports();
    await Sentry.close();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test(
    'reports made while held are sent, with their tags, on release',
    () async {
      ErrorReporter.holdUntilSentryStarts();
      expect(ErrorReporter.isHoldingReports, isTrue);
      ErrorReporter.report(StateError('boot'), tag: 'web.fatal');
      ErrorReporter.report(ArgumentError('frame'), tag: 'web.flutter_error');
      await settle();
      expect(sent, isEmpty);

      ErrorReporter.releaseHeldReports();
      expect(ErrorReporter.isHoldingReports, isFalse);
      await settle();
      expect(sent.map((e) => e.tags?['source']), [
        'web.fatal',
        'web.flutter_error',
      ]);
    },
  );

  test('at most heldLimit reports are kept', () async {
    ErrorReporter.holdUntilSentryStarts();
    for (var i = 0; i < ErrorReporter.heldLimit + 5; i++) {
      ErrorReporter.report(StateError('$i'));
    }
    ErrorReporter.releaseHeldReports();
    await settle();
    expect(sent, hasLength(ErrorReporter.heldLimit));
  });

  test('without a hold, reports go straight to Sentry', () async {
    ErrorReporter.report(StateError('direct'), tag: 'direct');
    await settle();
    expect(sent.single.tags?['source'], 'direct');
  });
}
